-- Rollback: restaura resolver (contención + continuidad + cercanía) y borra las RPC nuevas.
-- Las sesiones ya asignadas 'manual' conservan su zona.
drop function if exists public.listar_sesiones_sin_zona(uuid);
drop function if exists public.asignar_zona_sesiones(uuid, uuid[], uuid);
drop function if exists public.resolver_sesiones_sin_zona(uuid);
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
declare
  v_point geometry;
  v_cand  uuid;
  v_dist  double precision;
begin
  out_zona_id := null;
  out_metodo  := null;
  if p_encuesta_id is null then return; end if;

  -- 1) Contención
  out_zona_id := public.zona_de_punto(p_encuesta_id, p_lat, p_lng);
  if out_zona_id is not null then
    out_metodo := 'gps';
    return;
  end if;

  if p_lat is null or p_lng is null then
    return;
  end if;
  v_point := st_setsrid(st_makepoint(p_lng, p_lat), 4326);

  -- 2) Continuidad temporal
  if p_encuestador_id is not null and p_fecha is not null then
    select sr.zona_id into v_cand
    from public.sesiones_respuesta sr
    where sr.encuestador_id = p_encuestador_id
      and sr.encuesta_id    = p_encuesta_id
      and sr.zona_metodo    = 'gps'
      and sr.zona_id is not null
      and sr.completada_en is not null
      and sr.completada_en <  p_fecha
      and sr.completada_en >= p_fecha - interval '45 minutes'
    order by sr.completada_en desc
    limit 1;

    if v_cand is not null then
      select st_distance(ez.zona_geom::geography, v_point::geography)
        into v_dist
      from public.encuesta_zonas ez
      where ez.id = v_cand and ez.zona_geom is not null;

      if v_dist is not null and v_dist < 500 then
        out_zona_id := v_cand;
        out_metodo  := 'continuidad';
        return;
      end if;
    end if;
  end if;

  -- 3) Polígono más cercano (KNN con índice GiST)
  select ez.id into out_zona_id
  from public.encuesta_zonas ez
  where ez.encuesta_id = p_encuesta_id
    and ez.zona_geom is not null
  order by ez.zona_geom <-> v_point, ez.orden
  limit 1;

  if out_zona_id is not null then
    out_metodo := 'cercania';
  end if;
exception when others then
  out_zona_id := null;
  out_metodo  := null;
end;
$$;
