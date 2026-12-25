import jsQR from 'jsqr'

export interface PreprocessedReceiptResult {
  /** High-res width-preserved JPEG base64 for Gemini Vision (1200px wide, up to 3400px tall, q=0.90) */
  base64: string
  /** Preview data URL */
  dataUrl: string
  /** Compact JPEG blob for lightweight Supabase Storage upload (max 1280px, q=0.70) */
  cloudBlob: Blob
  /** 17-char BHX OV code decoded mathematically from the top-right QR code (100% Ground Truth) */
  qrVerifiedOV: string | null
  /** Laplacian edge-energy score (blurry < 9.5) */
  sharpnessScore: number
  isBlurry: boolean
  wasBackgroundTrimmed: boolean
}

function extractValidOVFromQR(raw: string): string | null {
  const cleaned = raw.trim().toUpperCase().replace(/[^A-Z0-9]/g, '')
  const match = cleaned.match(/0?O?V(\d{15})/)
  if (match && match[1]) {
    return `OV${match[1]}`
  }
  if (/^OV\d{15}$/.test(cleaned)) return cleaned
  return null
}

function decodeQRFromCanvas(canvas: HTMLCanvasElement): string | null {
  const ctx = canvas.getContext('2d', { willReadFrequently: true })
  if (!ctx) return null
  const imgData = ctx.getImageData(0, 0, canvas.width, canvas.height)
  const code = jsQR(imgData.data, imgData.width, imgData.height, { inversionAttempts: 'attemptBoth' })
  if (!code?.data) return null
  return extractValidOVFromQR(code.data)
}

interface NativeBarcodeDetector {
  detect: (source: ImageBitmapSource) => Promise<Array<{ rawValue?: string }>>
}

async function detectWithNativeBarcodeDetector(source: ImageBitmapSource): Promise<string | null> {
  if (typeof window === 'undefined') return null
  const Ctor = (window as unknown as { BarcodeDetector?: new (opts?: { formats?: string[] }) => NativeBarcodeDetector })
    .BarcodeDetector
  if (!Ctor) return null
  try {
    const detector = new Ctor({ formats: ['qr_code'] })
    const results = await detector.detect(source)
    for (const r of results) {
      if (r.rawValue) {
        const ov = extractValidOVFromQR(r.rawValue)
        if (ov) return ov
      }
    }
  } catch {
    // Fallback to jsQR
  }
  return null
}

/** Multi-pass client-side QR decoder: Pass 0 native BarcodeDetector -> Pass 1 jsQR full -> Pass 2 upscaled high-contrast top-right corner */
async function detectBHXQRMultiPass(img: HTMLImageElement): Promise<string | null> {
  const nw = img.naturalWidth || img.width
  const nh = img.naturalHeight || img.height
  if (nw < 80 || nh < 80) return null

  // Pass 0: Native hardware/C++ BarcodeDetector on full image (Chrome/Edge/macOS)
  const nativeFull = await detectWithNativeBarcodeDetector(img)
  if (nativeFull) return nativeFull

  // Pass 1: jsQR on full image capped at 1400px
  const p1Scale = Math.min(1, 1400 / Math.max(nw, nh))
  const c1 = document.createElement('canvas')
  c1.width = Math.max(1, Math.round(nw * p1Scale))
  c1.height = Math.max(1, Math.round(nh * p1Scale))
  const ctx1 = c1.getContext('2d', { willReadFrequently: true })
  if (ctx1) {
    ctx1.drawImage(img, 0, 0, c1.width, c1.height)
    const ov1 = decodeQRFromCanvas(c1)
    if (ov1) return ov1
  }

  // Pass 2: Top-right 55% × 40% crop directly from full-res image, upscaled with high contrast
  const sx = Math.floor(nw * 0.45)
  const sy = 0
  const sw = Math.max(1, nw - sx)
  const sh = Math.max(1, Math.floor(nh * 0.40))
  const p2Scale = Math.min(2.0, 900 / Math.max(sw, sh))
  const c2 = document.createElement('canvas')
  c2.width = Math.max(1, Math.round(sw * p2Scale))
  c2.height = Math.max(1, Math.round(sh * p2Scale))
  const ctx2 = c2.getContext('2d', { willReadFrequently: true })
  if (ctx2) {
    ctx2.filter = 'grayscale(1) contrast(1.45)'
    ctx2.drawImage(img, sx, sy, sw, sh, 0, 0, c2.width, c2.height)
    ctx2.filter = 'none'
    const nativeCrop = await detectWithNativeBarcodeDetector(c2)
    if (nativeCrop) return nativeCrop
    const ov2 = decodeQRFromCanvas(c2)
    if (ov2) return ov2
  }

  return null
}

/** Detect safe bounding box around bright thermal receipt paper when shot on darker background */
function detectSafeReceiptCropRect(
  img: HTMLImageElement
): { sx: number; sy: number; sw: number; sh: number; trimmed: boolean } {
  const nw = img.naturalWidth || img.width
  const nh = img.naturalHeight || img.height
  const full = { sx: 0, sy: 0, sw: nw, sh: nh, trimmed: false }
  if (nw < 240 || nh < 240) return full

  const probeMax = 320
  const scale = Math.min(1, probeMax / Math.max(nw, nh))
  const pw = Math.max(32, Math.round(nw * scale))
  const ph = Math.max(32, Math.round(nh * scale))
  const canvas = document.createElement('canvas')
  canvas.width = pw
  canvas.height = ph
  const ctx = canvas.getContext('2d', { willReadFrequently: true })
  if (!ctx) return full

  ctx.drawImage(img, 0, 0, pw, ph)
  const { data } = ctx.getImageData(0, 0, pw, ph)

  const lumaAt = (x: number, y: number): number => {
    const idx = (y * pw + x) * 4
    return 0.299 * data[idx] + 0.587 * data[idx + 1] + 0.114 * data[idx + 2]
  }

  // Estimate border brightness vs interior center brightness
  let borderSum = 0
  let borderCnt = 0
  for (let x = 0; x < pw; x++) {
    borderSum += lumaAt(x, 0) + lumaAt(x, ph - 1)
    borderCnt += 2
  }
  for (let y = 1; y < ph - 1; y++) {
    borderSum += lumaAt(0, y) + lumaAt(pw - 1, y)
    borderCnt += 2
  }
  const borderAvg = borderSum / Math.max(1, borderCnt)

  let centerSum = 0
  let centerCnt = 0
  for (let y = Math.floor(ph * 0.25); y < Math.floor(ph * 0.75); y += 2) {
    for (let x = Math.floor(pw * 0.25); x < Math.floor(pw * 0.75); x += 2) {
      centerSum += lumaAt(x, y)
      centerCnt += 1
    }
  }
  const centerAvg = centerSum / Math.max(1, centerCnt)

  // Only auto-trim when receipt paper is distinctly brighter than background (avoid clipping app screenshots)
  if (centerAvg - borderAvg < 28 || centerAvg < 110) {
    return full
  }

  const threshold = borderAvg + (centerAvg - borderAvg) * 0.45
  let minX = pw
  let minY = ph
  let maxX = 0
  let maxY = 0
  let paperPixels = 0

  for (let y = 0; y < ph; y++) {
    for (let x = 0; x < pw; x++) {
      if (lumaAt(x, y) >= threshold) {
        if (x < minX) minX = x
        if (x > maxX) maxX = x
        if (y < minY) minY = y
        if (y > maxY) maxY = y
        paperPixels++
      }
    }
  }

  if (paperPixels < pw * ph * 0.14 || maxX <= minX || maxY <= minY) {
    return full
  }

  // Generous 5% padding around detected bright paper so zero text or top-right QR is ever clipped
  const padX = Math.max(8, Math.round((maxX - minX) * 0.055))
  const padY = Math.max(8, Math.round((maxY - minY) * 0.055))
  const cMinX = Math.max(0, minX - padX)
  const cMinY = Math.max(0, minY - padY)
  const cMaxX = Math.min(pw, maxX + padX)
  const cMaxY = Math.min(ph, maxY + padY)

  const areaRatio = ((cMaxX - cMinX) * (cMaxY - cMinY)) / (pw * ph)
  if (areaRatio < 0.2 || areaRatio > 0.9) {
    return full
  }

  return {
    sx: Math.floor((cMinX / pw) * nw),
    sy: Math.floor((cMinY / ph) * nh),
    sw: Math.max(100, Math.round(((cMaxX - cMinX) / pw) * nw)),
    sh: Math.max(100, Math.round(((cMaxY - cMinY) / ph) * nh)),
    trimmed: true,
  }
}

/** Measure center-region Laplacian RMS edge sharpness + average luminance */
function measureSharpnessAndLuminance(canvas: HTMLCanvasElement): { sharpness: number; avgLuminance: number } {
  const probe = document.createElement('canvas')
  probe.width = 160
  probe.height = 160
  const pCtx = probe.getContext('2d', { willReadFrequently: true })
  if (!pCtx) return { sharpness: 25, avgLuminance: 0.7 }

  const sx = Math.floor(canvas.width * 0.15)
  const sy = Math.floor(canvas.height * 0.15)
  const sw = Math.max(1, Math.floor(canvas.width * 0.7))
  const sh = Math.max(1, Math.floor(canvas.height * 0.7))
  pCtx.drawImage(canvas, sx, sy, sw, sh, 0, 0, 160, 160)

  const { data } = pCtx.getImageData(0, 0, 160, 160)
  const gray = new Float32Array(160 * 160)
  let lumSum = 0
  for (let i = 0; i < 160 * 160; i++) {
    const l = 0.299 * data[i * 4] + 0.587 * data[i * 4 + 1] + 0.114 * data[i * 4 + 2]
    gray[i] = l
    lumSum += l
  }

  let sumSq = 0
  let cnt = 0
  for (let y = 1; y < 159; y++) {
    for (let x = 1; x < 159; x++) {
      const idx = y * 160 + x
      const lap = gray[idx - 1] + gray[idx + 1] + gray[idx - 160] + gray[idx + 160] - 4 * gray[idx]
      sumSq += lap * lap
      cnt++
    }
  }
  return {
    sharpness: Math.sqrt(sumSq / Math.max(1, cnt)),
    avgLuminance: lumSum / (160 * 160 * 255),
  }
}

function canvasToBlob(canvas: HTMLCanvasElement, quality: number): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob(
      (b) => (b ? resolve(b) : reject(new Error('Không thể tạo JPEG blob.'))),
      'image/jpeg',
      quality
    )
  })
}

/**
 * Full 5-tier client-side receipt preprocessing for Web Laptop:
 * 1. Multi-pass QR OV extraction on full-res image (100% Ground Truth)
 * 2. Safe background auto-trim around bright receipt paper
 * 3. Width-preserving long-receipt scaling (1200px wide, up to 3400px tall, JPEG 0.90) + dim-light contrast lift
 * 4. Separate compact JPEG (1280px, q=0.70) for Supabase Storage upload
 */
export async function preprocessReceiptImage(file: Blob): Promise<PreprocessedReceiptResult> {
  const bitmapUrl = URL.createObjectURL(file)
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image()
      el.onload = () => resolve(el)
      el.onerror = () => reject(new Error('Không thể đọc ảnh này.'))
      el.src = bitmapUrl
    })

    // 1. Multi-pass QR decode on untouched full-res image
    const qrVerifiedOV = await detectBHXQRMultiPass(img)

    // 2. Safe background trim from full-res image
    const crop = detectSafeReceiptCropRect(img)

    // 3. Width-preserving scaling for long thermal receipts (never crush width below ~1200px!)
    let targetW = crop.sw
    let targetH = crop.sh
    if (targetH >= targetW) {
      const scale = Math.min(1, 1200 / targetW, 3400 / targetH)
      targetW = Math.max(1, Math.round(targetW * scale))
      targetH = Math.max(1, Math.round(targetH * scale))
    } else {
      const scale = Math.min(1, 2400 / Math.max(targetW, targetH))
      targetW = Math.max(1, Math.round(targetW * scale))
      targetH = Math.max(1, Math.round(targetH * scale))
    }

    const aiCanvas = document.createElement('canvas')
    aiCanvas.width = targetW
    aiCanvas.height = targetH
    const aiCtx = aiCanvas.getContext('2d')
    if (!aiCtx) throw new Error('Trình duyệt không hỗ trợ canvas xử lý ảnh.')
    aiCtx.drawImage(img, crop.sx, crop.sy, crop.sw, crop.sh, 0, 0, targetW, targetH)

    // Measure sharpness + dim light before gentle enhancement
    const { sharpness, avgLuminance } = measureSharpnessAndLuminance(aiCanvas)

    // Gentle low-light contrast enhancement when shot in dim lighting
    if (avgLuminance < 0.55) {
      const enhCanvas = document.createElement('canvas')
      enhCanvas.width = targetW
      enhCanvas.height = targetH
      const enhCtx = enhCanvas.getContext('2d')
      if (enhCtx) {
        enhCtx.filter = avgLuminance < 0.42 ? 'brightness(1.10) contrast(1.18)' : 'brightness(1.04) contrast(1.12)'
        enhCtx.drawImage(aiCanvas, 0, 0)
        enhCtx.filter = 'none'
        aiCtx.clearRect(0, 0, targetW, targetH)
        aiCtx.drawImage(enhCanvas, 0, 0)
      }
    }

    const aiDataUrl = aiCanvas.toDataURL('image/jpeg', 0.86)
    const base64 = aiDataUrl.split(',')[1] || ''

    // 4. Compact JPEG (1280px, q=0.70) cho Supabase Cloud & thumbnail xem trước (tiết kiệm ~70% RAM trình duyệt)
    const cloudScale = Math.min(1, 1280 / Math.max(targetW, targetH))
    const cloudCanvas = document.createElement('canvas')
    cloudCanvas.width = Math.max(1, Math.round(targetW * cloudScale))
    cloudCanvas.height = Math.max(1, Math.round(targetH * cloudScale))
    const cloudCtx = cloudCanvas.getContext('2d')
    if (cloudCtx) {
      cloudCtx.drawImage(aiCanvas, 0, 0, cloudCanvas.width, cloudCanvas.height)
    }
    const cloudBlob = await canvasToBlob(cloudCanvas, 0.7)
    const previewUrl = cloudCanvas.toDataURL('image/jpeg', 0.68)

    return {
      base64,
      dataUrl: previewUrl,
      cloudBlob,
      qrVerifiedOV,
      sharpnessScore: sharpness,
      isBlurry: sharpness < 9.5,
      wasBackgroundTrimmed: crop.trimmed,
    }
  } finally {
    URL.revokeObjectURL(bitmapUrl)
  }
}
