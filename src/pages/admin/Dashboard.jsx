import { useState, useEffect, useRef } from 'react'
import { useNavigate } from 'react-router-dom'
import { supabase } from '../../lib/supabase'
import { crearRefrescoSuave } from '../../lib/refrescoSuave'
import { useAuth } from '../../hooks/useAuth'
import { Topbar } from '../../components/layout'
import { Spinner } from '../../components/ui'
import Chart from 'chart.js/auto'
import styles from './Page.module.css'

function MiniBarChart({ data, labels }) {
  const ref = useRef(null)
  useEffect(() => {
    if (!ref.current || !data.length) return
    const c = new Chart(ref.current.getContext('2d'), {
      type: 'bar',
      data: { labels, datasets: [{ data, backgroundColor: 'var(--accent)', borderRadius: 4, borderSkipped: false }] },
      options: {
        responsive: true, maintainAspectRatio: false,
        plugins: { legend: { display: false }, tooltip: { callbacks: { title: () => '' } } },
        scales: {
          x: { grid: { display: false }, ticks: { font: { size: 10 }, color: 'var(--ink4)' } },
          y: { display: false, beginAtZero: true },
        },
      },
    })
    return () => c.destroy()
  }, [data])
  return <canvas ref={ref} />
}

function KpiCard({ label, value, sub, color = 'var(--metric-a)', icon }) {
  const isZero = value === 0 || value === '0'
  return (
    <div style={{ background: 'var(--paper)', border: '1px solid var(--border)', borderRadius: 'var(--r2)', padding: '18px 20px', display: 'flex', flexDirection: 'column', gap: 4, borderLeft: `4px solid ${color}` }}>
      <div style={{ fontSize: 12, color: 'var(--ink3)', fontWeight: 600, display: 'flex', alignItems: 'center', gap: 6 }}>
        {icon && <span>{icon}</span>}{label}
      </div>
      <div style={{ fontFamily: 'var(--font-num)', fontSize: 25, fontWeight: 500, color: isZero ? 'var(--metric-zero)' : color, letterSpacing: '-0.01em', fontVariantNumeric: 'tabular-nums' }}>{value}</div>
      {sub && <div style={{ fontSize: 12, color: 'var(--ink3)' }}>{sub}</div>}
    </div>
  )
}

function EncuestaRow({ enc, onClick }) {
  const total = enc.completadas_count || 0
  const meta  = enc.meta_total || (enc.sesiones_count ? enc.sesiones_count * 2 : 300)
  const pct   = Math.min(100, Math.round((total / meta) * 100))
  const cfg = {
    publicada:    { label: 'Publicada',    color: 'var(--accent)', bg: '#d8f3dc' },
    en_proceso:   { label: 'En proceso',   color: '#0369a1', bg: '#e0f2fe' },
    para_revisar: { label: 'Para revisar', color: '#7c3aed', bg: '#f3e8ff' },
    pendiente:    { label: 'Pendiente',    color: '#b45309', bg: '#fef3c7' },
  }[enc.estado_produccion] || { label: enc.estado_produccion, color: 'var(--ink3)', bg: '#f1f5f9' }

  return (
    <div onClick={onClick}
      style={{ padding: '14px 16px', background: 'var(--paper)', border: '1px solid var(--border)', borderRadius: 'var(--r)', cursor: 'pointer', transition: 'box-shadow .15s' }}
      onMouseEnter={e => e.currentTarget.style.boxShadow = '0 2px 12px rgba(0,0,0,.08)'}
      onMouseLeave={e => e.currentTarget.style.boxShadow = 'none'}>
      <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12, marginBottom: enc.estado_produccion === 'publicada' ? 10 : 0 }}>
        <div style={{ flex: 1, minWidth: 0 }}>
          <div style={{ fontSize: 14, fontWeight: 700, color: 'var(--ink)', marginBottom: 2, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{enc.nombre}</div>
          <div style={{ fontSize: 12, color: 'var(--ink3)' }}>{enc.equipos_count || 0} equipo{enc.equipos_count !== 1 ? 's' : ''}</div>
        </div>
        <span style={{ padding: '3px 10px', borderRadius: 100, fontSize: 11, fontWeight: 700, background: cfg.bg, color: cfg.color, whiteSpace: 'nowrap', flexShrink: 0 }}>{cfg.label}</span>
      </div>
      {enc.estado_produccion === 'publicada' && (
        <>
          <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12, marginBottom: 5 }}>
            <span style={{ color: 'var(--ink3)' }}>Respuestas</span>
            <span style={{ fontWeight: 700, color: 'var(--accent)' }}>{total} <span style={{ color: 'var(--ink3)', fontWeight: 400 }}>de {meta} previstas</span></span>
          </div>
          <div style={{ height: 5, background: 'var(--surface2)', borderRadius: 3, overflow: 'hidden' }}>
            <div style={{ height: 5, background: 'var(--accent)', borderRadius: 3, width: `${pct}%`, transition: 'width .4s' }} />
          </div>
          <div style={{ fontSize: 11, color: 'var(--accent2)', marginTop: 4, fontWeight: 600 }}>{pct}%</div>
        </>
      )}
    </div>
  )
}

function EncuestadorRow({ enc, rank }) {
  const colores = ['#1a472a','#0369a1','#7c3aed','#b45309','#0891b2','#059669']
  const bg = colores[(rank - 1) % colores.length]
  const iniciales = enc.nombre_completo?.split(' ').map(n => n[0]).join('').slice(0, 2).toUpperCase() || '??'
  return (
    <div style={{ display: 'flex', alignItems: 'center', gap: 10, padding: '8px 0', borderBottom: '1px solid var(--border)' }}>
      <div style={{ width: 18, height: 18, borderRadius: 4, background: rank <= 3 ? '#fef3c7' : 'var(--surface)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 10, fontWeight: 800, color: rank <= 3 ? '#b45309' : 'var(--ink3)', flexShrink: 0 }}>{rank}</div>
      <div style={{ width: 32, height: 32, borderRadius: '50%', background: bg, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 12, fontWeight: 700, color: '#fff', flexShrink: 0 }}>{iniciales}</div>
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ fontSize: 13, fontWeight: 600, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{enc.nombre_completo}</div>
        <div style={{ fontSize: 11, color: 'var(--ink3)' }}>{enc.equipo_nombre || 'Sin equipo'}</div>
      </div>
      <div style={{ fontFamily: 'var(--font-num)', fontSize: 16, fontWeight: 500, fontVariantNumeric: 'tabular-nums', color: 'var(--accent)', flexShrink: 0 }}>{enc.total}</div>
    </div>
  )
}

// Pide los 4 datos del dashboard y los devuelve ya armados (sin tocar estado).
async function cargarDatosDashboard(orgId) {
  const out = {}
  try {
    const [kpisRes, encRes, diasRes, topRes] = await Promise.all([
      supabase.rpc('get_dashboard_kpis',         { p_org_id: orgId }),
      supabase.rpc('get_encuestas_con_sesiones',  { p_org_id: orgId }),
      supabase.rpc('get_sesiones_por_dia',        { p_org_id: orgId, p_dias: 7 }),
      supabase.rpc('get_top_encuestadores',       { p_org_id: orgId, p_dias: 7, p_limit: 6 }),
    ])
    if (kpisRes.data) out.kpis = kpisRes.data
    if (encRes.data)  out.encuestas = encRes.data
    if (topRes.data)  out.topEnc = topRes.data
    if (diasRes.data) {
      // Rellenar los 7 días aunque no haya datos
      const map = {}
      diasRes.data.forEach(d => { map[d.dia] = parseInt(d.total) })
      const dias = []
      const hoyIso = new Date().toISOString().slice(0, 10)
      for (let k = 6; k >= 0; k--) {
        const d = new Date(); d.setDate(d.getDate() - k)
        const iso = d.toISOString().slice(0, 10)
        dias.push({ label: d.toLocaleDateString('es-AR', { weekday: 'short' }), value: map[iso] || 0 })
      }
      out.hoy = map[hoyIso] || 0
      out.porDia = dias
    }
  } catch (e) { console.error(e) }
  return out
}

export default function Dashboard() {
  const { perfil } = useAuth()
  const navigate   = useNavigate()
  const orgId      = perfil?.organizacion_id

  const [loading,   setLoading]   = useState(true)
  const [kpis,      setKpis]      = useState({ enc_activas: 0, enc_total: 0 })
  const [encuestas, setEncuestas] = useState([])
  const [porDia,    setPorDia]    = useState([])
  const [topEnc,    setTopEnc]    = useState([])
  const [hoy,       setHoy]       = useState(0)


  // Realtime — actualizar contadores sin mostrar spinner de carga
  useEffect(() => {
    if (!orgId) return

    async function actualizarSilencioso() {
      // Sin setLoading(true) — actualiza en background sin parpadear
      try {
        const [kpisRes, encRes, diasRes, topRes] = await Promise.all([
          supabase.rpc('get_dashboard_kpis',        { p_org_id: orgId }),
          supabase.rpc('get_encuestas_con_sesiones', { p_org_id: orgId }),
          supabase.rpc('get_sesiones_por_dia',       { p_org_id: orgId, p_dias: 7 }),
          supabase.rpc('get_top_encuestadores',      { p_org_id: orgId, p_dias: 7, p_limit: 6 }),
        ])
        if (kpisRes.data)  setKpis(kpisRes.data)
        if (encRes.data)   setEncuestas(encRes.data)
        if (topRes.data)   setTopEnc(topRes.data)
        if (diasRes.data) {
          const map = {}
          diasRes.data.forEach(d => { map[d.dia] = parseInt(d.total) })
          const hoyIso = new Date().toISOString().slice(0, 10)
          const dias = []
          for (let i = 6; i >= 0; i--) {
            const d = new Date(); d.setDate(d.getDate() - i)
            const iso = d.toISOString().slice(0, 10)
            dias.push({ label: d.toLocaleDateString('es-AR', { weekday: 'short' }), value: map[iso] || 0 })
          }
          setHoy(map[hoyIso] || 0)
          setPorDia(dias)
        }
      } catch (e) { console.error('[realtime dashboard]', e) }
    }

    // Máximo una actualización cada 30 s y nunca con la pestaña oculta
    const refresco = crearRefrescoSuave(actualizarSilencioso, { minMs: 30_000 })

    const channel = supabase
      .channel(`dashboard-live-${orgId}`)
      .on('postgres_changes', {
        event: 'INSERT',
        schema: 'public',
        table: 'sesiones_respuesta',
      }, () => refresco.disparar())
      .subscribe((status) => {
        console.log('[realtime dashboard]', status)
      })

    // Polling cada 2 min como respaldo, sin spinner
    const interval = setInterval(refresco.disparar, 120_000)

    return () => {
      refresco.cancelar()
      clearInterval(interval)
      supabase.removeChannel(channel)
    }
  }, [orgId])

  // Carga inicial: la función pide los datos y devuelve el resultado; los setState
  // se hacen recién en el `.then` (no de forma síncrona dentro del efecto).
  useEffect(() => {
    if (!orgId) return
    let cancelado = false
    cargarDatosDashboard(orgId).then(d => {
      if (cancelado) return
      if (d.kpis)       setKpis(d.kpis)
      if (d.encuestas)  setEncuestas(d.encuestas)
      if (d.topEnc)     setTopEnc(d.topEnc)
      if (d.porDia)     { setHoy(d.hoy); setPorDia(d.porDia) }
      setLoading(false)
    })
    return () => { cancelado = true }
  }, [orgId])

  const encPublicadas   = encuestas.filter(e => e.estado_produccion === 'publicada')
  const encEnProduccion = encuestas.filter(e => ['pendiente', 'en_proceso', 'para_revisar'].includes(e.estado_produccion))
  const encCompletadas  = encuestas.filter(e => e.estado_produccion === 'completada')
  // Total de encuestas realizadas en toda la organización (viene del RPC, no solo de las publicadas)
  const totalResp     = kpis.total_sesiones
    ?? encuestas.reduce((s, e) => s + (parseInt(e.completadas_count) || 0), 0)

  if (loading) return (
    <div className={styles.page}>
      <Topbar title="Dashboard" />
      <div className={styles.content} style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', minHeight: 300 }}>
        <Spinner center size="lg" />
      </div>
    </div>
  )

  return (
    <div className={styles.page}>
      <Topbar title="Dashboard" />
      <div className={styles.content}>

        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: 14, marginBottom: 24 }}>
          <KpiCard icon="📋" label="Encuestas activas"     value={kpis.enc_activas ?? 0}                     sub="publicadas"     color="var(--metric-a)" />
          <KpiCard icon="✅" label="Total respuestas"      value={(totalResp || 0).toLocaleString('es-AR')} sub="todas las enc." color="var(--metric-b)" />
          <KpiCard icon="📅" label="Respuestas hoy"        value={hoy}                                      sub="del día"        color="var(--metric-c)" />
          <KpiCard icon="👤" label="Encuestadores activos" value={topEnc.length}                            sub="últimos 7 días" color="var(--metric-d)" />
        </div>

        <div style={{ display: 'grid', gridTemplateColumns: '1fr 320px', gap: 16, alignItems: 'start' }}>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>

            {porDia.length > 0 && (
              <div style={{ background: 'var(--paper)', border: '1px solid var(--border)', borderRadius: 'var(--r2)', padding: '16px 20px' }}>
                <div style={{ fontSize: 13, fontWeight: 700, color: 'var(--ink)', marginBottom: 12 }}>Respuestas por día — últimos 7 días</div>
                <div style={{ height: 80 }}>
                  <MiniBarChart data={porDia.map(d => d.value)} labels={porDia.map(d => d.label)} />
                </div>
              </div>
            )}

            {encPublicadas.length > 0 && (
              <div>
                <div style={{ fontSize: 12, fontWeight: 700, color: 'var(--ink3)', textTransform: 'uppercase', letterSpacing: 1, marginBottom: 10 }}>Encuestas en campo</div>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                  {encPublicadas.map(enc => <EncuestaRow key={enc.id} enc={enc} onClick={() => navigate(`/encuestas/${enc.id}`)} />)}
                </div>
              </div>
            )}

            {encEnProduccion.length > 0 && (
              <div>
                <div style={{ fontSize: 12, fontWeight: 700, color: 'var(--ink3)', textTransform: 'uppercase', letterSpacing: 1, marginBottom: 10 }}>En producción</div>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                  {encEnProduccion.map(enc => <EncuestaRow key={enc.id} enc={enc} onClick={() => navigate(`/encuestas/${enc.id}`)} />)}
                </div>
              </div>
            )}

            {encCompletadas.length > 0 && (
              <div>
                <div style={{ fontSize: 12, fontWeight: 700, color: 'var(--ink3)', textTransform: 'uppercase', letterSpacing: 1, marginBottom: 10 }}>Completadas</div>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                  {encCompletadas.map(enc => <EncuestaRow key={enc.id} enc={enc} onClick={() => navigate(`/encuestas/${enc.id}`)} />)}
                </div>
              </div>
            )}

            {encuestas.length === 0 && (
              <div className={styles.empty}>
                <p>Todavía no tenés encuestas.</p>
                <button onClick={() => navigate('/encuestas')} style={{ padding: '10px 20px', background: 'var(--accent)', color: '#fff', border: 'none', borderRadius: 'var(--r)', cursor: 'pointer', fontSize: 14, fontWeight: 600, fontFamily: 'DM Sans' }}>
                  Ir a encuestas
                </button>
              </div>
            )}
          </div>

          <div style={{ background: 'var(--paper)', border: '1px solid var(--border)', borderRadius: 'var(--r2)', padding: '16px 20px' }}>
            <div style={{ fontSize: 13, fontWeight: 700, color: 'var(--ink)', marginBottom: 4 }}>Top encuestadores</div>
            <div style={{ fontSize: 11, color: 'var(--ink3)', marginBottom: 14 }}>Últimos 7 días</div>
            {topEnc.length === 0
              ? <div style={{ fontSize: 13, color: 'var(--ink3)', textAlign: 'center', padding: '20px 0' }}>Sin actividad esta semana</div>
              : topEnc.map((enc, i) => <EncuestadorRow key={enc.encuestador_id} enc={enc} rank={i + 1} />)
            }
          </div>
        </div>
      </div>
    </div>
  )
}