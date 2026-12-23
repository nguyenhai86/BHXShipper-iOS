import React, { useEffect, useRef } from 'react'
import type { VisualVibe } from '../../domain'

interface AuroraStageProps {
  vibe: VisualVibe
}

interface Particle {
  x: number
  y: number
  vx: number
  vy: number
  r: number
  colorIdx: number
  phase: number
}

const PALETTES: Record<VisualVibe, { orbs: string[]; particles: string[]; lineColor: string }> = {
  cyber: {
    orbs: [
      'rgba(16, 185, 129, 0.34)',
      'rgba(6, 182, 212, 0.30)',
      'rgba(244, 63, 94, 0.22)',
      'rgba(245, 158, 11, 0.20)',
      'rgba(59, 130, 246, 0.26)',
    ],
    particles: ['#34d399', '#22d3ee', '#38bdf8', '#fbbf24', '#fb7185'],
    lineColor: '34, 211, 238',
  },
  hyper: {
    orbs: [
      'rgba(0, 255, 179, 0.42)',
      'rgba(0, 229, 255, 0.40)',
      'rgba(255, 46, 147, 0.34)',
      'rgba(255, 196, 0, 0.30)',
      'rgba(56, 189, 248, 0.36)',
    ],
    particles: ['#00ffb3', '#00e5ff', '#ff4da6', '#ffd166', '#60a5fa'],
    lineColor: '0, 229, 255',
  },
  aurora: {
    orbs: [
      'rgba(16, 185, 129, 0.24)',
      'rgba(14, 165, 233, 0.22)',
      'rgba(244, 114, 182, 0.19)',
      'rgba(251, 191, 36, 0.20)',
      'rgba(45, 212, 191, 0.22)',
    ],
    particles: ['#059669', '#0284c7', '#0d9488', '#d97706', '#e11d48'],
    lineColor: '14, 165, 233',
  },
}

/**
 * Live 60fps Aurora Nebula + Mouse-Reactive Particle Constellation Canvas
 * + Global Holographic Card Spotlight & Subtle 3D Tilt Pointer Tracker
 */
export const AuroraStage: React.FC<AuroraStageProps> = ({ vibe }) => {
  const canvasRef = useRef<HTMLCanvasElement | null>(null)
  const vibeRef = useRef<VisualVibe>(vibe)

  useEffect(() => {
    vibeRef.current = vibe
  }, [vibe])

  // 1. Live Canvas: Morphing Aurora Orbs + Interactive Mouse-Reactive Constellation Particles
  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas) return
    const ctx = canvas.getContext('2d')
    if (!ctx) return

    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    let width = window.innerWidth
    let height = window.innerHeight
    const dpr = Math.min(window.devicePixelRatio || 1, 1.5)

    const resize = () => {
      width = window.innerWidth
      height = window.innerHeight
      canvas.width = Math.floor(width * dpr)
      canvas.height = Math.floor(height * dpr)
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
    }
    resize()
    window.addEventListener('resize', resize)

    const count = Math.min(54, Math.max(26, Math.floor((width * height) / 28000)))
    const particles: Particle[] = Array.from({ length: count }, (_, i) => ({
      x: Math.random() * width,
      y: Math.random() * height,
      vx: (Math.random() - 0.5) * 0.42,
      vy: (Math.random() - 0.5) * 0.42,
      r: 1.4 + Math.random() * 2.1,
      colorIdx: i % 5,
      phase: Math.random() * Math.PI * 2,
    }))

    const pointer = { x: -9999, y: -9999, active: false }
    const onMove = (e: MouseEvent) => {
      pointer.x = e.clientX
      pointer.y = e.clientY
      pointer.active = true
    }
    const onLeave = () => {
      pointer.active = false
    }
    window.addEventListener('mousemove', onMove, { passive: true })
    window.addEventListener('mouseleave', onLeave)

    let rafId = 0
    let t = 0

    const draw = () => {
      t += reducedMotion ? 0.0005 : 0.0075
      const pal = PALETTES[vibeRef.current]
      ctx.clearRect(0, 0, width, height)

      // Morphing liquid aurora clouds
      const orbConfigs = [
        { cx: 0.18 + Math.sin(t * 0.7) * 0.12, cy: 0.14 + Math.cos(t * 0.6) * 0.1, r: Math.max(width, height) * 0.34 },
        { cx: 0.84 + Math.cos(t * 0.55) * 0.11, cy: 0.22 + Math.sin(t * 0.8) * 0.12, r: Math.max(width, height) * 0.32 },
        { cx: 0.65 + Math.sin(t * 0.5 + 1.4) * 0.14, cy: 0.85 + Math.cos(t * 0.65) * 0.1, r: Math.max(width, height) * 0.30 },
        { cx: 0.28 + Math.cos(t * 0.45 + 2.2) * 0.12, cy: 0.78 + Math.sin(t * 0.52) * 0.11, r: Math.max(width, height) * 0.27 },
        { cx: 0.52 + Math.sin(t * 0.62 + 3.1) * 0.15, cy: 0.48 + Math.cos(t * 0.48) * 0.12, r: Math.max(width, height) * 0.28 },
      ]

      ctx.save()
      ctx.globalCompositeOperation = vibeRef.current === 'aurora' ? 'source-over' : 'screen'
      for (let i = 0; i < orbConfigs.length; i++) {
        const cfg = orbConfigs[i]
        const ox = cfg.cx * width
        const oy = cfg.cy * height
        const grad = ctx.createRadialGradient(ox, oy, 0, ox, oy, cfg.r)
        grad.addColorStop(0, pal.orbs[i])
        grad.addColorStop(1, 'rgba(0, 0, 0, 0)')
        ctx.fillStyle = grad
        ctx.beginPath()
        ctx.arc(ox, oy, cfg.r, 0, Math.PI * 2)
        ctx.fill()
      }

      // Cursor energy halo on the canvas itself
      if (pointer.active && !reducedMotion) {
        const cursorGrad = ctx.createRadialGradient(pointer.x, pointer.y, 0, pointer.x, pointer.y, 240)
        const alpha = vibeRef.current === 'hyper' ? 0.24 : vibeRef.current === 'cyber' ? 0.16 : 0.11
        cursorGrad.addColorStop(0, `rgba(${pal.lineColor}, ${alpha})`)
        cursorGrad.addColorStop(1, 'rgba(0, 0, 0, 0)')
        ctx.fillStyle = cursorGrad
        ctx.beginPath()
        ctx.arc(pointer.x, pointer.y, 240, 0, Math.PI * 2)
        ctx.fill()
      }
      ctx.restore()

      // Floating glowing stardust + neural constellation links
      const speedMul = vibeRef.current === 'hyper' ? 1.45 : 1
      for (let i = 0; i < particles.length; i++) {
        const p = particles[i]
        if (!reducedMotion) {
          p.x += p.vx * speedMul
          p.y += p.vy * speedMul
          if (p.x < -20) p.x = width + 20
          if (p.x > width + 20) p.x = -20
          if (p.y < -20) p.y = height + 20
          if (p.y > height + 20) p.y = -20
        }

        const twinkle = 0.55 + 0.45 * Math.sin(t * 2.4 + p.phase)
        let extraGlow = 0

        if (pointer.active) {
          const dx = p.x - pointer.x
          const dy = p.y - pointer.y
          const dist = Math.hypot(dx, dy)
          if (dist < 175) {
            extraGlow = 1 - dist / 175
            ctx.strokeStyle = `rgba(${pal.lineColor}, ${(extraGlow * (vibeRef.current === 'aurora' ? 0.25 : 0.42)).toFixed(3)})`
            ctx.lineWidth = 1
            ctx.beginPath()
            ctx.moveTo(p.x, p.y)
            ctx.lineTo(pointer.x, pointer.y)
            ctx.stroke()
          }
        }

        // Subtle particle-to-particle links
        for (let j = i + 1; j < particles.length; j++) {
          const q = particles[j]
          const d = Math.hypot(p.x - q.x, p.y - q.y)
          if (d < 120) {
            const a = (1 - d / 120) * (vibeRef.current === 'aurora' ? 0.12 : vibeRef.current === 'hyper' ? 0.25 : 0.17)
            ctx.strokeStyle = `rgba(${pal.lineColor}, ${a.toFixed(3)})`
            ctx.lineWidth = 0.75
            ctx.beginPath()
            ctx.moveTo(p.x, p.y)
            ctx.lineTo(q.x, q.y)
            ctx.stroke()
          }
        }

        ctx.globalAlpha = Math.min(1, (vibeRef.current === 'aurora' ? 0.45 : 0.72) * twinkle + extraGlow * 0.4)
        ctx.fillStyle = pal.particles[p.colorIdx]
        ctx.beginPath()
        ctx.arc(p.x, p.y, p.r + extraGlow * 1.6, 0, Math.PI * 2)
        ctx.fill()
      }
      ctx.globalAlpha = 1

      if (!reducedMotion) {
        rafId = window.requestAnimationFrame(draw)
      }
    }

    draw()

    return () => {
      window.cancelAnimationFrame(rafId)
      window.removeEventListener('resize', resize)
      window.removeEventListener('mousemove', onMove)
      window.removeEventListener('mouseleave', onLeave)
    }
  }, [])

  // 2. Global Holographic Cursor Spotlight & Subtle 3D Tilt on Cards / Hero / Modals
  useEffect(() => {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return

    let activeTiltEl: HTMLElement | null = null

    const onPointerMove = (e: MouseEvent) => {
      const target = e.target as HTMLElement | null
      if (!target) return

      const surface = target.closest(
        '.card, .kpi-card, .hero-cash-card, .page-hero-banner, .modal-dialog, .drawer-panel, .scan-dropzone'
      ) as HTMLElement | null

      if (activeTiltEl && activeTiltEl !== surface) {
        activeTiltEl.style.removeProperty('--rx')
        activeTiltEl.style.removeProperty('--ry')
        activeTiltEl = null
      }

      if (!surface) return
      const rect = surface.getBoundingClientRect()
      const x = e.clientX - rect.left
      const y = e.clientY - rect.top
      surface.style.setProperty('--mx', `${x.toFixed(1)}px`)
      surface.style.setProperty('--my', `${y.toFixed(1)}px`)

      // Subtle 3D perspective tilt ONLY on hero / kpi / banner cards (keeps forms & tables rock-solid)
      if (
        surface.classList.contains('kpi-card') ||
        surface.classList.contains('hero-cash-card') ||
        surface.classList.contains('page-hero-banner')
      ) {
        const nx = x / Math.max(rect.width, 1) - 0.5
        const ny = y / Math.max(rect.height, 1) - 0.5
        const maxDeg = surface.classList.contains('kpi-card') ? 6 : 2.5
        surface.style.setProperty('--rx', `${(-ny * maxDeg).toFixed(2)}deg`)
        surface.style.setProperty('--ry', `${(nx * maxDeg).toFixed(2)}deg`)
        activeTiltEl = surface
      }
    }

    const onPointerOut = (e: MouseEvent) => {
      if (!e.relatedTarget && activeTiltEl) {
        activeTiltEl.style.removeProperty('--rx')
        activeTiltEl.style.removeProperty('--ry')
        activeTiltEl = null
      }
    }

    window.addEventListener('mousemove', onPointerMove, { passive: true })
    window.addEventListener('mouseout', onPointerOut)
    return () => {
      window.removeEventListener('mousemove', onPointerMove)
      window.removeEventListener('mouseout', onPointerOut)
    }
  }, [])

  return <canvas ref={canvasRef} className="aurora-canvas" aria-hidden="true" />
}
