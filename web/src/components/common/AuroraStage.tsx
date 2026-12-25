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
      'rgba(16, 185, 129, 0.32)',
      'rgba(6, 182, 212, 0.28)',
      'rgba(244, 63, 94, 0.20)',
      'rgba(59, 130, 246, 0.24)',
    ],
    particles: ['#34d399', '#22d3ee', '#38bdf8', '#fbbf24', '#fb7185'],
    lineColor: '34, 211, 238',
  },
  hyper: {
    orbs: [
      'rgba(0, 255, 179, 0.38)',
      'rgba(0, 229, 255, 0.36)',
      'rgba(255, 46, 147, 0.30)',
      'rgba(56, 189, 248, 0.32)',
    ],
    particles: ['#00ffb3', '#00e5ff', '#ff4da6', '#ffd166', '#60a5fa'],
    lineColor: '0, 229, 255',
  },
  aurora: {
    orbs: [
      'rgba(16, 185, 129, 0.22)',
      'rgba(14, 165, 233, 0.20)',
      'rgba(244, 114, 182, 0.17)',
      'rgba(45, 212, 191, 0.20)',
    ],
    particles: ['#059669', '#0284c7', '#0d9488', '#d97706', '#e11d48'],
    lineColor: '14, 165, 233',
  },
}

/**
 * High-efficiency Hyper-Aurora Nebula + Constellation Canvas:
 * - DPR capped at 1.0 (soft gradients look identical with ~2.25x fewer pixels)
 * - Smooth 24fps frame pacing + auto-pauses when tab is hidden (0% idle CPU/GPU)
 * - Squared-distance particle checks (zero Math.hypot in inner loop)
 * - rAF-throttled pointer spotlight & subtle 3D tilt (zero per-pixel reflow jank)
 */
export const AuroraStage: React.FC<AuroraStageProps> = ({ vibe }) => {
  const canvasRef = useRef<HTMLCanvasElement | null>(null)
  const vibeRef = useRef<VisualVibe>(vibe)

  useEffect(() => {
    vibeRef.current = vibe
  }, [vibe])

  // 1. Efficient 24fps Aurora Canvas (auto-pauses on tab hide)
  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas) return
    const ctx = canvas.getContext('2d', { alpha: true, desynchronized: true })
    if (!ctx) return

    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    let width = window.innerWidth
    let height = window.innerHeight

    const resize = () => {
      width = window.innerWidth
      height = window.innerHeight
      // Soft aurora clouds look identical at DPR 1.0 while saving >55% fill-rate on Retina/HiDPI laptops
      canvas.width = Math.max(1, Math.floor(width))
      canvas.height = Math.max(1, Math.floor(height))
    }
    resize()
    window.addEventListener('resize', resize, { passive: true })

    const count = Math.min(28, Math.max(16, Math.floor((width * height) / 62000)))
    const particles: Particle[] = Array.from({ length: count }, (_, i) => ({
      x: Math.random() * width,
      y: Math.random() * height,
      vx: (Math.random() - 0.5) * 0.65,
      vy: (Math.random() - 0.5) * 0.65,
      r: 1.4 + Math.random() * 1.9,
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
    let lastDrawTime = 0
    let t = 0
    const FRAME_MS = 1000 / 24
    const POINTER_LINK_SQ = 160 * 160
    const PAIR_LINK_SQ = 115 * 115

    const drawFrame = (now: number) => {
      if (document.hidden) {
        rafId = 0
        return
      }
      if (!reducedMotion && now - lastDrawTime < FRAME_MS) {
        rafId = window.requestAnimationFrame(drawFrame)
        return
      }
      lastDrawTime = now

      t += reducedMotion ? 0.001 : 0.014
      const currentVibe = vibeRef.current
      const pal = PALETTES[currentVibe]
      ctx.clearRect(0, 0, width, height)

      const maxDim = Math.max(width, height)
      const orbConfigs = [
        { cx: 0.18 + Math.sin(t * 0.7) * 0.11, cy: 0.15 + Math.cos(t * 0.6) * 0.09, r: maxDim * 0.34 },
        { cx: 0.84 + Math.cos(t * 0.55) * 0.10, cy: 0.24 + Math.sin(t * 0.75) * 0.11, r: maxDim * 0.32 },
        { cx: 0.62 + Math.sin(t * 0.5 + 1.4) * 0.13, cy: 0.84 + Math.cos(t * 0.62) * 0.09, r: maxDim * 0.30 },
        { cx: 0.28 + Math.cos(t * 0.45 + 2.2) * 0.11, cy: 0.76 + Math.sin(t * 0.5) * 0.10, r: maxDim * 0.27 },
      ]

      ctx.save()
      ctx.globalCompositeOperation = currentVibe === 'aurora' ? 'source-over' : 'screen'
      for (let i = 0; i < orbConfigs.length; i++) {
        const cfg = orbConfigs[i]
        const ox = cfg.cx * width
        const oy = cfg.cy * height
        const grad = ctx.createRadialGradient(ox, oy, 0, ox, oy, cfg.r)
        grad.addColorStop(0, pal.orbs[i])
        grad.addColorStop(1, 'rgba(0, 0, 0, 0)')
        ctx.fillStyle = grad
        ctx.fillRect(ox - cfg.r, oy - cfg.r, cfg.r * 2, cfg.r * 2)
      }
      ctx.restore()

      const speedMul = currentVibe === 'hyper' ? 1.35 : 1
      const baseAlpha = currentVibe === 'aurora' ? 0.45 : 0.72
      const pairAlphaMul = currentVibe === 'aurora' ? 0.11 : currentVibe === 'hyper' ? 0.22 : 0.15
      const ptrAlphaMul = currentVibe === 'aurora' ? 0.22 : 0.36

      for (let i = 0; i < particles.length; i++) {
        const p = particles[i]
        if (!reducedMotion) {
          p.x += p.vx * speedMul
          p.y += p.vy * speedMul
          if (p.x < -16) p.x = width + 16
          else if (p.x > width + 16) p.x = -16
          if (p.y < -16) p.y = height + 16
          else if (p.y > height + 16) p.y = -16
        }

        let extraGlow = 0
        if (pointer.active) {
          const dx = p.x - pointer.x
          const dy = p.y - pointer.y
          const distSq = dx * dx + dy * dy
          if (distSq < POINTER_LINK_SQ) {
            extraGlow = 1 - Math.sqrt(distSq) / 160
            ctx.strokeStyle = `rgba(${pal.lineColor}, ${(extraGlow * ptrAlphaMul).toFixed(2)})`
            ctx.lineWidth = 1
            ctx.beginPath()
            ctx.moveTo(p.x, p.y)
            ctx.lineTo(pointer.x, pointer.y)
            ctx.stroke()
          }
        }

        for (let j = i + 1; j < particles.length; j++) {
          const q = particles[j]
          const dx = p.x - q.x
          const dy = p.y - q.y
          const dSq = dx * dx + dy * dy
          if (dSq < PAIR_LINK_SQ) {
            const a = (1 - Math.sqrt(dSq) / 115) * pairAlphaMul
            ctx.strokeStyle = `rgba(${pal.lineColor}, ${a.toFixed(2)})`
            ctx.lineWidth = 0.75
            ctx.beginPath()
            ctx.moveTo(p.x, p.y)
            ctx.lineTo(q.x, q.y)
            ctx.stroke()
          }
        }

        const twinkle = 0.58 + 0.42 * Math.sin(t * 2.1 + p.phase)
        ctx.globalAlpha = Math.min(1, baseAlpha * twinkle + extraGlow * 0.35)
        ctx.fillStyle = pal.particles[p.colorIdx]
        ctx.beginPath()
        ctx.arc(p.x, p.y, p.r + extraGlow * 1.4, 0, Math.PI * 2)
        ctx.fill()
      }
      ctx.globalAlpha = 1

      if (!reducedMotion) {
        rafId = window.requestAnimationFrame(drawFrame)
      }
    }

    const startLoop = () => {
      if (!rafId && !document.hidden) {
        rafId = window.requestAnimationFrame(drawFrame)
      }
    }

    const onVisibilityChange = () => {
      if (document.hidden) {
        if (rafId) {
          window.cancelAnimationFrame(rafId)
          rafId = 0
        }
      } else {
        startLoop()
      }
    }

    document.addEventListener('visibilitychange', onVisibilityChange)
    startLoop()

    return () => {
      if (rafId) window.cancelAnimationFrame(rafId)
      document.removeEventListener('visibilitychange', onVisibilityChange)
      window.removeEventListener('resize', resize)
      window.removeEventListener('mousemove', onMove)
      window.removeEventListener('mouseleave', onLeave)
    }
  }, [])

  // 2. rAF-Throttled Holographic Spotlight & 3D Tilt (ONLY on featured hero/KPI cards, zero reflow spam!)
  useEffect(() => {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return

    let activeTiltEl: HTMLElement | null = null
    let pendingEvent: MouseEvent | null = null
    let frameId = 0

    const flushPointer = () => {
      frameId = 0
      const e = pendingEvent
      pendingEvent = null
      if (!e) return

      const target = e.target as HTMLElement | null
      if (!target) return

      const surface = target.closest(
        '.kpi-card, .hero-cash-card, .page-hero-banner, .scan-dropzone'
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
      surface.style.setProperty('--mx', `${x.toFixed(0)}px`)
      surface.style.setProperty('--my', `${y.toFixed(0)}px`)

      if (!surface.classList.contains('scan-dropzone')) {
        const nx = x / Math.max(rect.width, 1) - 0.5
        const ny = y / Math.max(rect.height, 1) - 0.5
        const maxDeg = surface.classList.contains('kpi-card') ? 5 : 2
        surface.style.setProperty('--rx', `${(-ny * maxDeg).toFixed(2)}deg`)
        surface.style.setProperty('--ry', `${(nx * maxDeg).toFixed(2)}deg`)
        activeTiltEl = surface
      }
    }

    const onPointerMove = (e: MouseEvent) => {
      pendingEvent = e
      if (!frameId) {
        frameId = window.requestAnimationFrame(flushPointer)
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
      if (frameId) window.cancelAnimationFrame(frameId)
      window.removeEventListener('mousemove', onPointerMove)
      window.removeEventListener('mouseout', onPointerOut)
    }
  }, [])

  return <canvas ref={canvasRef} className="aurora-canvas" aria-hidden="true" />
}
