-- Rollback de 20261104000000_opciones_grupo.sql
-- Quita 'grupo' de las funciones y borra la columna (se pierden los grupos cargados).
-- Ejecutar ANTES de borrar la columna, por eso el orden de abajo.

do $$
declare
  v_def text;
  v_new text;
begin
  v_def := pg_get_functiondef('public.get_encuesta_full(uuid,uuid,uuid,uuid,date,date,uuid[])'::regprocedure);
  v_new := replace(v_def, '''orden'', o.orden, ''grupo'', o.grupo)', '''orden'', o.orden)');
  execute v_new;

  v_def := pg_get_functiondef('public.obtener_encuesta_publica(text)'::regprocedure);
  v_new := replace(v_def, '''orden'', o.orden, ''grupo'', o.grupo)', '''orden'', o.orden)');
  execute v_new;

  v_def := pg_get_functiondef('public.duplicar_encuesta(uuid,text)'::regprocedure);
  v_new := replace(v_def, 'insert into opciones_pregunta (pregunta_id, texto, orden, grupo)', 'insert into opciones_pregunta (pregunta_id, texto, orden)');
  v_new := replace(v_new, 'opcion_origen.texto, opcion_origen.orden, opcion_origen.grupo)', 'opcion_origen.texto, opcion_origen.orden)');
  execute v_new;
end $$;

alter table public.opciones_pregunta drop column if exists grupo;
