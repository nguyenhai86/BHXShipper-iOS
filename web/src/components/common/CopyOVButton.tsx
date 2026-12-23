import React, { useState } from 'react'
import { Check, Copy } from 'lucide-react'
import { useShipperStore } from '../../store/useShipperStore'

export async function copyTextReliable(text: string): Promise<boolean> {
  const value = text.trim()
  if (!value) return false
  try {
    if (navigator.clipboard && window.isSecureContext) {
      await navigator.clipboard.writeText(value)
      return true
    }
  } catch {
    // fallback below
  }
  try {
    const ta = document.createElement('textarea')
    ta.value = value
    ta.style.position = 'fixed'
    ta.style.opacity = '0'
    ta.style.left = '-9999px'
    document.body.appendChild(ta)
    ta.focus()
    ta.select()
    const ok = document.execCommand('copy')
    document.body.removeChild(ta)
    return ok
  } catch {
    return false
  }
}

interface CopyOVButtonProps {
  code: string
  label?: string
  variant?: 'pill' | 'button' | 'icon'
  title?: string
}

export const CopyOVButton: React.FC<CopyOVButtonProps> = ({
  code,
  label,
  variant = 'pill',
  title,
}) => {
  const { notify } = useShipperStore()
  const [copied, setCopied] = useState(false)

  const clean = (code || '').trim()
  if (!clean) return null

  const handleClick = async (e: React.MouseEvent) => {
    e.stopPropagation()
    const ok = await copyTextReliable(clean)
    if (ok) {
      setCopied(true)
      notify(`Đã copy ${label || 'mã OV'}: ${clean}`, 'success')
      window.setTimeout(() => setCopied(false), 1400)
    } else {
      notify('Không thể tự sao chép — hãy bôi đen và Ctrl+C.', 'warning')
    }
  }

  if (variant === 'button') {
    return (
      <button
        type="button"
        className={`btn btn-sm ${copied ? 'btn-primary' : ''}`}
        onClick={(e) => void handleClick(e)}
        title={title || `Sao chép nhanh ${clean}`}
      >
        {copied ? <Check size={13} /> : <Copy size={13} />}
        <span>{copied ? 'Đã copy' : label || 'Copy mã OV'}</span>
      </button>
    )
  }

  if (variant === 'icon') {
    return (
      <button
        type="button"
        className={`btn btn-sm ${copied ? 'btn-primary' : ''}`}
        onClick={(e) => void handleClick(e)}
        title={title || `Copy ${clean}`}
        aria-label={`Copy ${clean}`}
      >
        {copied ? <Check size={13} /> : <Copy size={13} />}
      </button>
    )
  }

  return (
    <button
      type="button"
      className={`ov-copy-pill mono ${copied ? 'copied' : ''}`}
      onClick={(e) => void handleClick(e)}
      title={title || `Bấm để copy nhanh ${clean}`}
    >
      <span>{clean}</span>
      {copied ? <Check size={12} /> : <Copy size={12} />}
    </button>
  )
}
