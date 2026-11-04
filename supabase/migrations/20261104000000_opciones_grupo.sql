-- Bloques (grupos con título) en las opciones de una pregunta.
--
-- opciones_pregunta.grupo (text, nullable): opciones consecutivas (por orden) con
-- el mismo grupo forman un bloque que la app muestra con su título. null = sin
-- bloque (comportamiento anterior). Las opciones siguen siendo opciones normales:
-- reportes y respuestas no cambian. Apps viejas ignoran el campo.
--
-- Las funciones se parchean sobre su definición VIGENTE en la base (pg_get_functiondef
-- + replace) en vez de copiar el cuerpo, para no pisar cambios que no estén en
-- migraciones. Si el texto a reemplazar no existe, la migración falla (no queda a medias).
--
-- Funciones tocadas: get_encuesta_full, obtener_encuesta_publica, duplicar_encuesta.
-- Rollback: 20261104000000_opciones_grupo_rollback.sql

alter table public.opciones_pregunta add column if not exists grupo text;

do $$
declare
  v_def text;
  v_new text;
begin
  -- get_encuesta_full
  v_def := pg_get_functiondef('public.get_encuesta_full(uuid,uuid,uuid,uuid,date,date,uuid[])'::regprocedure);
  v_new := replace(v_def, '''orden'', o.orden)', '''orden'', o.orden, ''grupo'', o.grupo)');
  if v_new = v_def then raise exception 'get_encuesta_full: patrón no encontrado'; end if;
  execute v_new;

  -- obtener_encuesta_publica
  v_def := pg_get_functiondef('public.obtener_encuesta_publica(text)'::regprocedure);
  v_new := replace(v_def, '''orden'', o.orden)', '''orden'', o.orden, ''grupo'', o.grupo)');
  if v_new = v_def then raise exception 'obtener_encuesta_publica: patrón no encontrado'; end if;
  execute v_new;

  -- duplicar_encuesta
  v_def := pg_get_functiondef('public.duplicar_encuesta(uuid,text)'::regprocedure);
  v_new := replace(v_def, 'insert into opciones_pregunta (pregunta_id, texto, orden)', 'insert into opciones_pregunta (pregunta_id, texto, orden, grupo)');
  v_new := replace(v_new, 'opcion_origen.texto, opcion_origen.orden)', 'opcion_origen.texto, opcion_origen.orden, opcion_origen.grupo)');
  if v_new = v_def or position('opcion_origen.grupo' in v_new) = 0 then raise exception 'duplicar_encuesta: patrón no encontrado'; end if;
  execute v_new;
end $$;
