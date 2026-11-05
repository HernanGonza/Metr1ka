-- Apagar la autoasignación de zonas.
--
-- auto_asignar_encuestador() la llamaba cada celular en cada carga de la lista
-- de encuestas (cada ~60 s) y, si el encuestador no tenía ninguna asignación
-- activa en una encuesta publicada, le CREABA asignaciones en todas las zonas de
-- su equipo. Decisión: las asignaciones se hacen solo a mano desde el panel.
--
-- Se mantiene la función con la MISMA firma (devuelve una tabla vacía) para que
-- las versiones viejas de la app que todavía la llaman no fallen. No borra las
-- asignaciones ya creadas.
--
-- Rollback: 20261105120000_apagar_auto_asignar_encuestador_rollback.sql

CREATE OR REPLACE FUNCTION public.auto_asignar_encuestador()
 RETURNS TABLE(zona_id uuid, asignacion_id uuid, es_nueva boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  -- Autoasignación desactivada: no inserta ni devuelve nada.
  RETURN;
END;
$function$;
