import * as turf from '@turf/turf'

// Validación previa al guardado de una zona (area_geojson de encuesta_zonas).
//
// Por qué existe: los triggers de la base (encuesta_zona_geom y, en cada
// guardado de encuesta, sesion_resolver_zona) trabajan con el polígono y
// tragan cualquier error: un polígono roto o gigante se guardaba sin aviso y
// después cargaba a la base en cada encuesta. Los umbrales son holgados
// respecto de las zonas reales (hoy: <= 40 vértices y <= 2 km²) para no
// bloquear trabajo legítimo; ajustarlos acá si hiciera falta.
export const MAX_VERTICES_ZONA = 3000
export const MAX_AREA_KM2_ZONA = 100

function anillos(geom) {
  if (geom?.type === 'Polygon') return [geom.coordinates]
  if (geom?.type === 'MultiPolygon') return geom.coordinates
  return null
}

/**
 * Devuelve null si el GeoJSON de la zona es válido, o un mensaje en español
 * con el motivo. Solo mira las features con properties.tipo === 'zona'.
 */
export function validarGeojsonZona(geojson, nombre = 'la zona') {
  const feats = (geojson?.features || []).filter(f => f?.properties?.tipo === 'zona')
  if (!feats.length) return null

  for (const f of feats) {
    const poligonos = anillos(f.geometry)
    if (!poligonos) return `El área de ${nombre} no es un polígono (${f.geometry?.type || 'sin geometría'}).`

    let vertices = 0
    for (const poligono of poligonos) {
      for (const anillo of poligono) {
        if (!Array.isArray(anillo) || anillo.length < 4) {
          return `El polígono de ${nombre} tiene un contorno con menos de 3 puntos.`
        }
        const a = anillo[0]; const z = anillo[anillo.length - 1]
        if (a[0] !== z[0] || a[1] !== z[1]) return `El polígono de ${nombre} no está cerrado.`
        for (const [lng, lat] of anillo) {
          if (!Number.isFinite(lng) || !Number.isFinite(lat) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
            return `El polígono de ${nombre} tiene coordenadas inválidas.`
          }
        }
        vertices += anillo.length
      }
    }
    if (vertices > MAX_VERTICES_ZONA) {
      return `El polígono de ${nombre} tiene ${vertices} vértices (máximo ${MAX_VERTICES_ZONA}). Simplificalo antes de guardar.`
    }

    try {
      if (turf.kinks(f).features.length > 0) {
        return `El polígono de ${nombre} se cruza a sí mismo. Corregí el contorno antes de guardar.`
      }
    } catch { /* si no se puede evaluar, no bloqueamos por esto */ }

    let km2
    try { km2 = turf.area(f) / 1e6 } catch { return `No se pudo calcular el área de ${nombre}.` }
    if (!(km2 > 0)) return `El polígono de ${nombre} tiene área cero.`
    if (km2 > MAX_AREA_KM2_ZONA) {
      return `El polígono de ${nombre} ocupa ${km2.toFixed(1)} km² (máximo ${MAX_AREA_KM2_ZONA}). Revisá que esté bien dibujado.`
    }

  }
  return null
}
