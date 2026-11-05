// Refresco "suave" para paneles en vivo.
//
// Antes cada panel abierto consultaba la base cada 20 s y, además, por cada
// respuesta nueva que entraba (debounce de 800 ms). Con varias pestañas abiertas
// durante un operativo eso se multiplicaba y cargaba la base. Esto limita:
//  - como máximo una ejecución cada `minMs`, sin importar cuántos eventos lleguen;
//  - nada se ejecuta con la pestaña oculta: queda pendiente y corre al volver.
//
// Uso: const r = crearRefrescoSuave(fn); r.disparar() en cada evento / intervalo;
// r.cancelar() al desmontar.
export function crearRefrescoSuave(fn, { minMs = 30_000 } = {}) {
  let ultimo = 0
  let timer = null
  let pendiente = false

  const correr = () => {
    timer = null
    if (document.visibilityState !== 'visible') { pendiente = true; return }
    pendiente = false
    ultimo = Date.now()
    fn()
  }

  const disparar = () => {
    if (timer) return
    timer = setTimeout(correr, Math.max(0, minMs - (Date.now() - ultimo)))
  }

  const alCambiarVisibilidad = () => {
    if (document.visibilityState === 'visible' && pendiente) disparar()
  }
  document.addEventListener('visibilitychange', alCambiarVisibilidad)

  const cancelar = () => {
    if (timer) clearTimeout(timer)
    timer = null
    document.removeEventListener('visibilitychange', alCambiarVisibilidad)
  }
  return { disparar, cancelar }
}
