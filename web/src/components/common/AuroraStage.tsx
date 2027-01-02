import React, { useEffect, useRef } from 'react'
import type { VisualVibe } from '../../domain'

interface AuroraStageProps {
  vibe: VisualVibe
}

/**
 * TIDE × Apple Serene Ambient Aura Canvas:
 * - Soft slow-breathing watercolor mist clouds (NO cyberpunk particle webs / harsh neon dots)
 * - Silky 30fps GPU-friendly pacing + pauses automatically when tab is hidden
 * - Ultra-subtle Apple pointer sheen & micro-depth (max 1.5deg) on featured hero cards only
 */
const AURA_PALETTES: Record<VisualVibe, string[]> = {
  aurora: [
    'rgba(247, 155, 120, 0.16)', // TIDE sunrise peach
    'rgba(238, 110, 128, 0.11)', // TIDE soft rose
    'rgba(67, 100, 216, 0.10)', // TIDE serene periwinkle
    'rgba(35, 150, 110, 0.08)', // Calm sage mist
  ],
  cyber: [
    'rgba(41, 151, 255, 0.16)', // Apple Pro blue
    'rgba(96, 120, 224, 0.14)', // TIDE Sleep twilight indigo
    'rgba(50, 192, 141, 0.10)', // Calm night sage
    'rgba(238, 110, 128, 0.08)', // Soft dusk horizon
  ],
  hyper: [
    'rgba(247, 155, 120, 0.18)', // TIDE warm coral-peach
    'rgba(238, 110, 128, 0.15)', // Sunset rose
    'rgba(148, 108, 192, 0.12)', // Soft plum twilight
    'rgba(242, 178, 120, 0.10)', // Warm amber dusk
  ],
}

export const AuroraStage: React.FC<AuroraStageProps> = ({ vibe }) => {
  const canvasRef = useRef<HTMLCanvasElement | null>(null)
  const vibeRef = useRef<VisualVibe>(vibe)

  useEffect(() => {
    vibeRef.current = vibe
  }, [vibe])

  // 1. Calm TIDE breathing gradient mist (zero particle mesh clutter)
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
      canvas.width = Math.max(1, Math.floor(width * 0.75))
      canvas.height = Math.max(1, Math.floor(height * 0.75))
    }
    resize()
    window.addEventListener('resize', resize, { passive: true })

    let rafId = 0
    let lastDrawTime = 0
    let t = 0
    const FRAME_MS = 1000 / 30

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

      t += reducedMotion ? 0 : 0.0045
      const currentVibe = vibeRef.current
      const orbs = AURA_PALETTES[currentVibe]
      const cw = canvas.width
      const ch = canvas.height
      const maxDim = Math.max(cw, ch)

      ctx.clearRect(0, 0, cw, ch)

      const configs = [
        { cx: 0.16 + Math.sin(t * 0.7) * 0.06, cy: 0.12 + Math.cos(t * 0.55) * 0.05, r: maxDim * 0.44 },
        { cx: 0.84 + Math.cos(t * 0.5) * 0.06, cy: 0.18 + Math.sin(t * 0.65) * 0.06, r: maxDim * 0.40 },
        { cx: 0.74 + Math.sin(t * 0.45 + 1.4) * 0.07, cy: 0.86 + Math.cos(t * 0.5) * 0.05, r: maxDim * 0.42 },
        { cx: 0.24 + Math.cos(t * 0.4 + 2.2) * 0.06, cy: 0.80 + Math.sin(t * 0.48) * 0.06, r: maxDim * 0.36 },
      ]

      ctx.save()
      ctx.globalCompositeOperation = 'source-over'
      for (let i = 0; i < configs.length; i++) {
        const cfg = configs[i]
        const ox = cfg.cx * cw
        const oy = cfg.cy * ch
        const grad = ctx.createRadialGradient(ox, oy, 0, ox, oy, cfg.r)
        grad.addColorStop(0, orbs[i])
        grad.addColorStop(1, 'rgba(0, 0, 0, 0)')
        ctx.fillStyle = grad
        ctx.fillRect(ox - cfg.r, oy - cfg.r, cfg.r * 2, cfg.r * 2)
      }
      ctx.restore()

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
    }
  }, [])

  // 2. Subtle Apple-grade pointer light reflection (gentle 1.2deg depth on hero banners only)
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

      const surface = target.closest('.hero-cash-card, .page-hero-banner') as HTMLElement | null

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

      const nx = x / Math.max(rect.width, 1) - 0.5
      const ny = y / Math.max(rect.height, 1) - 0.5
      surface.style.setProperty('--rx', `${(-ny * 1.4).toFixed(2)}deg`)
      surface.style.setProperty('--ry', `${(nx * 1.4).toFixed(2)}deg`)
      activeTiltEl = surface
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
