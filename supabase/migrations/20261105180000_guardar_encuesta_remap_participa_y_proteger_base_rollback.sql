-- Rollback de 20261105180000_guardar_encuesta_remap_participa_y_proteger_base.sql
--
-- 1) guardar_encuesta_completa: vuelve a statement_timeout de 90 s y SIN remapeo
--    de la pregunta base. Es la versión que había en producción antes del cambio
--    (la del 5/11 12:58 UTC): conserva el reenganche de asignación huérfana, el
--    GPS requerido y los filtros que descartan respuestas de preguntas inexistentes.
--    No es la de 20261030000000: aquella no tenía esos filtros.
--
-- 2) generar_preguntas_base: vuelve a la versión SIN protección (borra y recrea la
--    pregunta base cada vez). Es el texto original leído con pg_get_functiondef
--    antes de agregar la protección (no estaba en ninguna migración del repo).
--    Con esta versión, regenerar la pregunta base borra en cascada las respuestas
--    de participación ya cargadas.

CREATE OR REPLACE FUNCTION public.generar_preguntas_base(p_encuesta_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_count_no_base int;
BEGIN
  -- Contar preguntas no-base existentes
  SELECT COUNT(*) INTO v_count_no_base
  FROM preguntas
  WHERE encuesta_id = p_encuesta_id AND es_base = false;

  -- Borrar preguntas base anteriores PRIMERO
  DELETE FROM preguntas
  WHERE encuesta_id = p_encuesta_id AND es_base = true;

  -- Temporalmente mover las no-base a órdenes altos para evitar conflictos
  IF v_count_no_base > 0 THEN
    UPDATE preguntas
    SET orden = orden + 1000
    WHERE encuesta_id = p_encuesta_id AND es_base = false;
  END IF;

  -- Insertar la pregunta de participación en orden 1
  INSERT INTO preguntas (encuesta_id, texto, tipo, requerida, orden, es_base, clave_base, condicionales)
  VALUES (
    p_encuesta_id,
    '¿Desea participar en la encuesta?',
    'si_no', true, 1, true, 'participa',
    '{"logica":"OR","reglas":[{"respuesta":"No","accion":"finalizar","destino_id":""}]}'::jsonb
  );

  -- Reasignar órdenes consecutivos a las no-base a partir de 2
  IF v_count_no_base > 0 THEN
    WITH ranked AS (
      SELECT id, ROW_NUMBER() OVER (ORDER BY orden) + 1 AS nuevo_orden
      FROM preguntas
      WHERE encuesta_id = p_encuesta_id AND es_base = false
    )
    UPDATE preguntas p
    SET orden = r.nuevo_orden
    FROM ranked r
    WHERE p.id = r.id;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.guardar_encuesta_completa(p_asignacion_id uuid DEFAULT NULL::uuid, p_latitud numeric DEFAULT NULL::numeric, p_longitud numeric DEFAULT NULL::numeric, p_respuestas jsonb DEFAULT NULL::jsonb, p_razon_no_respuesta text DEFAULT NULL::text, p_participa_pregunta_id uuid DEFAULT NULL::uuid, p_encuestador_id uuid DEFAULT NULL::uuid, p_iniciada_en timestamp with time zone DEFAULT NULL::timestamp with time zone, p_idempotency_key uuid DEFAULT NULL::uuid, p_completada_en_dispositivo timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_sesion_id uuid;
  v_encuestador_id uuid;
  v_encuesta_id uuid;
begin
  set local statement_timeout = '90s';

  if p_idempotency_key is not null then
    select id into v_sesion_id from sesiones_respuesta where idempotency_key = p_idempotency_key;
    if v_sesion_id is not null then return v_sesion_id; end if;
  end if;

  v_encuesta_id := (
    select ez.encuesta_id from asignaciones_encuesta ae
    join encuesta_zonas ez on ez.id = ae.encuesta_zona_id
    where ae.id = p_asignacion_id
  );
  if v_encuesta_id is null then
    v_encuesta_id := (
      select p.encuesta_id from preguntas p
      where p.id = coalesce(p_participa_pregunta_id, nullif(p_respuestas->0->>'pregunta_id', '')::uuid)
    );
  end if;

  if p_asignacion_id is not null and v_encuesta_id is not null
     and not exists (select 1 from asignaciones_encuesta where id = p_asignacion_id)
  then
    p_asignacion_id := coalesce((
      select ae.id from asignaciones_encuesta ae
      join encuesta_zonas ez on ez.id = ae.encuesta_zona_id
      where ae.encuestador_id = coalesce(p_encuestador_id, auth.uid())
        and ae.activo = true and ez.encuesta_id = v_encuesta_id
      order by ae.id limit 1
    ), p_asignacion_id);
  end if;

  if (p_latitud is null or p_longitud is null)
     and v_encuesta_id is not null
     and coalesce((select (valor)::text = 'true' from configuracion_sistema where clave = 'exigir_gps_en_guardado'), false)
     and exists (select 1 from encuestas e where e.id = v_encuesta_id and e.tipo_encuesta = 'callejera')
  then
    raise exception 'GPS_REQUERIDO: la encuesta callejera no puede guardarse sin latitud y longitud'
      using errcode = 'P0001';
  end if;

  v_encuestador_id := coalesce(
    p_encuestador_id,
    (select ae.encuestador_id from asignaciones_encuesta ae where ae.id = p_asignacion_id),
    auth.uid()
  );

  begin
    insert into sesiones_respuesta (asignacion_id, encuesta_id, encuestador_id, latitud, longitud, iniciada_en, completada_en, idempotency_key, completada_en_dispositivo)
    values (p_asignacion_id, v_encuesta_id, v_encuestador_id, p_latitud, p_longitud, coalesce(p_iniciada_en, now()), now(), p_idempotency_key, p_completada_en_dispositivo)
    returning id into v_sesion_id;
  exception when unique_violation then
    select id into v_sesion_id from sesiones_respuesta where idempotency_key = p_idempotency_key;
    return v_sesion_id;
  end;

  if p_razon_no_respuesta is not null and p_participa_pregunta_id is not null then
    insert into respuestas (sesion_id, pregunta_id, valor_texto)
    select v_sesion_id, p_participa_pregunta_id, p_razon_no_respuesta
    where exists (select 1 from preguntas where id = p_participa_pregunta_id);
    return v_sesion_id;
  end if;

  if p_respuestas is not null and jsonb_array_length(p_respuestas) > 0 then
    insert into respuestas (sesion_id, pregunta_id, opcion_id, valor_texto, valor_numero, valor_booleano)
    select
      v_sesion_id,
      (elem->>'pregunta_id')::uuid,
      (select o.id from opciones_pregunta o where o.id = nullif(trim(elem->>'opcion_id'), '')::uuid),
      case when elem ? 'valor_texto'    and elem->>'valor_texto'    is not null then elem->>'valor_texto'    else null end,
      case when elem ? 'valor_numero'   and elem->>'valor_numero'   is not null then (elem->>'valor_numero')::numeric else null end,
      case when elem ? 'valor_booleano' and elem->>'valor_booleano' is not null then (elem->>'valor_booleano')::boolean else null end
    from jsonb_array_elements(p_respuestas) as elem
    where elem->>'pregunta_id' is not null
      and exists (select 1 from preguntas pq where pq.id = (elem->>'pregunta_id')::uuid);
  end if;

  return v_sesion_id;
end;
$function$;
