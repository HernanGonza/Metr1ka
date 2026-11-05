-- Deja en el repo dos cambios que YA ESTÁN APLICADOS en producción (5/11).
-- Las definiciones son las vigentes en la base (pg_get_functiondef), sin reescribir.
--
-- 1) guardar_encuesta_completa
--    - statement_timeout local de 15 s (antes 90 s): una consulta colgada ya no
--      ocupa una conexión durante minutos.
--    - Remapeo de la pregunta base: tras insertar la sesión se busca la pregunta
--      con clave_base = 'participa' de la encuesta (v_participa_id). Si un
--      pregunta_id recibido (en p_respuestas o p_participa_pregunta_id) ya no
--      existe en preguntas (encuesta regenerada, celular con el id viejo), se
--      reemplaza por v_participa_id; si no hay v_participa_id, se descarta esa
--      respuesta.
--    - Se mantiene todo lo demás: idempotencia, reenganche de asignación huérfana,
--      GPS requerido (flag exigir_gps_en_guardado) y resolución de zona (trigger).
--
-- 2) generar_preguntas_base
--    - Si ya existe la pregunta es_base = true y clave_base = 'participa' de la
--      encuesta, hace RETURN sin borrar ni recrear nada. Motivo: borrarla elimina
--      en cascada todas las respuestas de participación (pasó el 5/11 al cambiar
--      el estado de San Vicente de completada a publicada).
--
-- Rollback: 20261105180000_guardar_encuesta_remap_participa_y_proteger_base_rollback.sql

CREATE OR REPLACE FUNCTION public.generar_preguntas_base(p_encuesta_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_count_no_base int;
BEGIN
  -- PROTECCIÓN: si la pregunta base ya existe, NO se borra ni se recrea.
  -- Borrarla elimina en cascada todas las respuestas de participación ya cargadas.
  IF EXISTS (SELECT 1 FROM preguntas WHERE encuesta_id = p_encuesta_id AND es_base = true AND clave_base = 'participa') THEN
    RETURN;
  END IF;

  SELECT COUNT(*) INTO v_count_no_base
  FROM preguntas
  WHERE encuesta_id = p_encuesta_id AND es_base = false;

  DELETE FROM preguntas
  WHERE encuesta_id = p_encuesta_id AND es_base = true;

  IF v_count_no_base > 0 THEN
    UPDATE preguntas SET orden = orden + 1000
    WHERE encuesta_id = p_encuesta_id AND es_base = false;
  END IF;

  INSERT INTO preguntas (encuesta_id, texto, tipo, requerida, orden, es_base, clave_base, condicionales)
  VALUES (
    p_encuesta_id,
    '¿Desea participar en la encuesta?',
    'si_no', true, 1, true, 'participa',
    '{"logica":"OR","reglas":[{"respuesta":"No","accion":"finalizar","destino_id":""}]}'::jsonb
  );

  IF v_count_no_base > 0 THEN
    WITH ranked AS (
      SELECT id, ROW_NUMBER() OVER (ORDER BY orden) + 1 AS nuevo_orden
      FROM preguntas
      WHERE encuesta_id = p_encuesta_id AND es_base = false
    )
    UPDATE preguntas p SET orden = r.nuevo_orden FROM ranked r WHERE p.id = r.id;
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
  v_participa_id uuid;
begin
  set local statement_timeout = '15s';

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

  -- Pregunta base "participa" vigente (si la encuesta se regeneró, los celulares pueden traer el id viejo)
  v_participa_id := (select p.id from preguntas p where p.encuesta_id = v_encuesta_id and p.clave_base = 'participa' limit 1);

  if p_razon_no_respuesta is not null and p_participa_pregunta_id is not null then
    insert into respuestas (sesion_id, pregunta_id, valor_texto)
    select v_sesion_id,
           case when exists (select 1 from preguntas where id = p_participa_pregunta_id) then p_participa_pregunta_id else v_participa_id end,
           p_razon_no_respuesta
    where exists (select 1 from preguntas where id = p_participa_pregunta_id) or v_participa_id is not null;
    return v_sesion_id;
  end if;

  if p_respuestas is not null and jsonb_array_length(p_respuestas) > 0 then
    insert into respuestas (sesion_id, pregunta_id, opcion_id, valor_texto, valor_numero, valor_booleano)
    select
      v_sesion_id,
      case when exists (select 1 from preguntas pq where pq.id = (elem->>'pregunta_id')::uuid) then (elem->>'pregunta_id')::uuid else v_participa_id end,
      (select o.id from opciones_pregunta o where o.id = nullif(trim(elem->>'opcion_id'), '')::uuid),
      case when elem ? 'valor_texto'    and elem->>'valor_texto'    is not null then elem->>'valor_texto'    else null end,
      case when elem ? 'valor_numero'   and elem->>'valor_numero'   is not null then (elem->>'valor_numero')::numeric else null end,
      case when elem ? 'valor_booleano' and elem->>'valor_booleano' is not null then (elem->>'valor_booleano')::boolean else null end
    from jsonb_array_elements(p_respuestas) as elem
    where elem->>'pregunta_id' is not null
      and (exists (select 1 from preguntas pq where pq.id = (elem->>'pregunta_id')::uuid) or v_participa_id is not null);
  end if;

  return v_sesion_id;
end;
$function$;
