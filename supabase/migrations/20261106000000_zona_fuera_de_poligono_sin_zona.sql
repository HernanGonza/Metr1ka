-- Sesiones fuera de todo polígono: quedan "Sin zona" y se asignan a mano.
--
-- Antes: si el GPS caía fuera de todos los polígonos, resolver_zona_sesion lo
-- metía en la zona del mismo encuestador de los últimos 45 min (continuidad) o en
-- la más cercana (cercanía). Ahora solo cuenta la contención (zona_metodo='gps'):
-- si no cae en ningún polígono, zona_id queda NULL (aparece como "Sin zona" y no
-- se pierde nada). Después el admin puede crear zonas nuevas y/o asignarlas.
--
-- HISTÓRICOS: no se tocan (las 'cercania'/'continuidad' ya guardadas quedan igual).
-- Nuevo zona_metodo = 'manual' (zona_por_gps NULL, así no cuenta como "fuera de polígono").
--
-- Rollback: 20261106000000_zona_fuera_de_poligono_sin_zona_rollback.sql

-- 1) Resolver: solo contención
create or replace function public.resolver_zona_sesion(
  p_encuesta_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_encuestador_id uuid default null,
  p_fecha timestamptz default null,
  out out_zona_id uuid,
  out out_metodo text
)
language plpgsql
stable security definer
set search_path to 'public'
as $$
begin
  out_zona_id := null;
  out_metodo  := null;
  if p_encuesta_id is null then return; end if;

  out_zona_id := public.zona_de_punto(p_encuesta_id, p_lat, p_lng);
  if out_zona_id is not null then
    out_metodo := 'gps';
  end if;
exception when others then
  out_zona_id := null;
  out_metodo  := null;
end;
$$;

-- 2) Listar sesiones sin zona de una encuesta (para el panel)
create or replace function public.listar_sesiones_sin_zona(p_encuesta_id uuid)
returns table (
  sesion_id uuid,
  encuestador_id uuid,
  encuestador_nombre text,
  latitud numeric,
  longitud numeric,
  completada_en timestamptz
)
language plpgsql
stable security definer
set search_path to 'public'
as $$
begin
  if mi_rol() is null or mi_organizacion() is null
     or mi_rol() not in ('admin','gestor','superadmin') then
    raise exception 'No autorizado';
  end if;
  if not exists (select 1 from encuestas where id = p_encuesta_id and organizacion_id = mi_organizacion()) then
    raise exception 'Encuesta no encontrada en la organización';
  end if;

  return query
  select sr.id, sr.encuestador_id, pf.nombre_completo, sr.latitud::numeric, sr.longitud::numeric, sr.completada_en
  from sesiones_respuesta sr
  left join perfiles pf on pf.id = sr.encuestador_id
  where sr.encuesta_id = p_encuesta_id
    and sr.zona_id is null
    and sr.completada_en is not null
  order by sr.completada_en desc;
end;
$$;

-- 3) Asignar sesiones a una zona (o p_zona_id NULL = volver a "Sin zona")
create or replace function public.asignar_zona_sesiones(
  p_encuesta_id uuid,
  p_sesion_ids uuid[],
  p_zona_id uuid
) returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
  v_zona_nombre text;
  v_equipo_id uuid;
  v_equipo_nombre text;
begin
  if mi_rol() is null or mi_organizacion() is null
     or mi_rol() not in ('admin','gestor','superadmin') then
    raise exception 'No autorizado';
  end if;
  if not exists (select 1 from encuestas where id = p_encuesta_id and organizacion_id = mi_organizacion()) then
    raise exception 'Encuesta no encontrada en la organización';
  end if;

  if p_zona_id is not null then
    select ez.nombre, ez.equipo_id, eq.nombre
      into v_zona_nombre, v_equipo_id, v_equipo_nombre
    from encuesta_zonas ez
    left join equipos eq on eq.id = ez.equipo_id
    where ez.id = p_zona_id and ez.encuesta_id = p_encuesta_id;
    if v_zona_nombre is null then
      raise exception 'La zona no pertenece a esta encuesta';
    end if;
  end if;

  update sesiones_respuesta sr
  set zona_id      = p_zona_id,
      zona_nombre  = v_zona_nombre,
      zona_metodo  = case when p_zona_id is null then null else 'manual' end,
      zona_por_gps = null,
      equipo_id     = case when p_zona_id is not null and v_equipo_id is not null then v_equipo_id else sr.equipo_id end,
      equipo_nombre = case when p_zona_id is not null and v_equipo_id is not null then v_equipo_nombre else sr.equipo_nombre end
  where sr.encuesta_id = p_encuesta_id
    and sr.id = any(p_sesion_ids);

  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- 4) Re-resolver por GPS las sesiones sin zona (tras crear/editar zonas)
create or replace function public.resolver_sesiones_sin_zona(p_encuesta_id uuid)
returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_n integer;
begin
  if mi_rol() is null or mi_organizacion() is null
     or mi_rol() not in ('admin','gestor','superadmin') then
    raise exception 'No autorizado';
  end if;
  if not exists (select 1 from encuestas where id = p_encuesta_id and organizacion_id = mi_organizacion()) then
    raise exception 'Encuesta no encontrada en la organización';
  end if;

  with r as (
    select sr.id, public.zona_de_punto(p_encuesta_id, sr.latitud::double precision, sr.longitud::double precision) as zid
    from sesiones_respuesta sr
    where sr.encuesta_id = p_encuesta_id and sr.zona_id is null
      and sr.latitud is not null and sr.longitud is not null
  )
  update sesiones_respuesta sr
  set zona_id = r.zid,
      zona_nombre = ez.nombre,
      zona_metodo = 'gps',
      zona_por_gps = true,
      equipo_id = coalesce(ez.equipo_id, sr.equipo_id),
      equipo_nombre = coalesce(eq.nombre, sr.equipo_nombre)
  from r
  join encuesta_zonas ez on ez.id = r.zid
  left join equipos eq on eq.id = ez.equipo_id
  where sr.id = r.id and r.zid is not null;

  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

grant execute on function public.listar_sesiones_sin_zona(uuid) to authenticated;
grant execute on function public.asignar_zona_sesiones(uuid, uuid[], uuid) to authenticated;
grant execute on function public.resolver_sesiones_sin_zona(uuid) to authenticated;
