-- Rollback: restaura la autoasignación original de auto_asignar_encuestador().
CREATE OR REPLACE FUNCTION public.auto_asignar_encuestador()
 RETURNS TABLE(zona_id uuid, asignacion_id uuid, es_nueva boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_encuestador_id uuid := auth.uid();
  v_zona           record;
  v_asignacion_id  uuid;
  v_es_nueva       boolean;
BEGIN
  FOR v_zona IN
    SELECT ez.id AS zona_id, ez.encuesta_id
    FROM equipo_encuestadores ee
    JOIN encuesta_zonas ez ON ez.equipo_id = ee.equipo_id
    JOIN encuestas e       ON e.id = ez.encuesta_id
    WHERE ee.encuestador_id = v_encuestador_id
      AND e.estado_produccion = 'publicada'
      AND e.tipo_encuesta <> 'online'
      AND (e.fecha_inicio IS NULL OR e.fecha_inicio <= CURRENT_DATE)
      AND (e.fecha_fin    IS NULL OR e.fecha_fin    >= CURRENT_DATE)
  LOOP
    IF EXISTS (
      SELECT 1 FROM asignaciones_encuesta ae
      JOIN encuesta_zonas ez2 ON ez2.id = ae.encuesta_zona_id
      WHERE ae.encuestador_id = v_encuestador_id
        AND ez2.encuesta_id = v_zona.encuesta_id
        AND ae.activo = true
    ) THEN
      SELECT id INTO v_asignacion_id
      FROM asignaciones_encuesta
      WHERE encuestador_id   = v_encuestador_id
        AND encuesta_zona_id = v_zona.zona_id
        AND activo = true
      LIMIT 1;

      IF v_asignacion_id IS NOT NULL THEN
        zona_id       := v_zona.zona_id;
        asignacion_id := v_asignacion_id;
        es_nueva      := false;
        RETURN NEXT;
      END IF;
      CONTINUE;
    END IF;

    SELECT id INTO v_asignacion_id
    FROM asignaciones_encuesta
    WHERE encuestador_id   = v_encuestador_id
      AND encuesta_zona_id = v_zona.zona_id
      AND activo = true
    LIMIT 1;

    IF v_asignacion_id IS NULL THEN
      INSERT INTO asignaciones_encuesta (encuestador_id, encuesta_zona_id, activo)
      VALUES (v_encuestador_id, v_zona.zona_id, true)
      RETURNING id INTO v_asignacion_id;
      v_es_nueva := true;
    ELSE
      v_es_nueva := false;
    END IF;

    zona_id       := v_zona.zona_id;
    asignacion_id := v_asignacion_id;
    es_nueva      := v_es_nueva;
    RETURN NEXT;
  END LOOP;
END;
$function$;
