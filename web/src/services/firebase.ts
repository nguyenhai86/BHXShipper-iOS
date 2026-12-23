import { initializeApp } from 'firebase/app'
import {
  GoogleAuthProvider,
  getAuth,
  onAuthStateChanged,
  signInWithPopup,
  signOut,
  type User,
} from 'firebase/auth'
import {
  doc,
  getDoc,
  getFirestore,
  onSnapshot,
  serverTimestamp,
  setDoc,
  type Timestamp,
  type Unsubscribe,
} from 'firebase/firestore'
import firebaseConfig from '../../firebase-applet-config.json'
import type { GeminiAPIKeyEntry, WebAppSettings, ZaloQuickTemplate } from '../types/models'
import { DEFAULT_ZALO_TEMPLATES } from '../types/models'
import { cleanSupabaseKey, normalizeSupabaseUrl } from './supabaseSync'

const app = initializeApp(firebaseConfig)
export const firestoreDb = getFirestore(app, firebaseConfig.firestoreDatabaseId)
export const firebaseAuth = getAuth(app)

export type OperationType = 'create' | 'update' | 'delete' | 'list' | 'get' | 'write'

export interface FirestoreErrorInfo {
  error: string
  operationType: OperationType
  path: string | null
  authInfo: {
    userId?: string | null
    email?: string | null
    emailVerified?: boolean | null
    isAnonymous?: boolean | null
    tenantId?: string | null
    providerInfo?: { providerId?: string | null; email?: string | null }[]
  }
}

export function handleFirestoreError(
  error: unknown,
  operationType: OperationType,
  path: string | null
): never {
  const u = firebaseAuth.currentUser
  const errInfo: FirestoreErrorInfo = {
    error: error instanceof Error ? error.message : String(error),
    operationType,
    path,
    authInfo: {
      userId: u?.uid,
      email: u?.email,
      emailVerified: u?.emailVerified,
      isAnonymous: u?.isAnonymous,
      tenantId: u?.tenantId,
      providerInfo: u?.providerData?.map((p) => ({ providerId: p.providerId, email: p.email })) || [],
    },
  }
  console.error('Firestore Error: ', JSON.stringify(errInfo))
  throw new Error(JSON.stringify(errInfo))
}

export function isEmbeddedFrame(): boolean {
  try {
    return window.self !== window.top
  } catch {
    return true
  }
}

export function getStandaloneBrowserUrl(): string {
  const url = new URL(window.location.href)
  if (url.hostname === '127.0.0.1') {
    url.hostname = 'localhost'
  }
  return url.toString()
}

export async function signInWithGooglePopup(): Promise<{
  user: User | null
  needsExternalBrowser?: boolean
  errorCode?: string
  message?: string
}> {
  const standaloneUrl = new URL(window.location.href)
  if (standaloneUrl.hostname === '127.0.0.1') {
    standaloneUrl.hostname = 'localhost'
    window.location.replace(standaloneUrl.toString())
    return { user: null }
  }

  try {
    const provider = new GoogleAuthProvider()
    provider.setCustomParameters({ prompt: 'select_account' })
    const cred = await signInWithPopup(firebaseAuth, provider)
    return { user: cred.user }
  } catch (err) {
    const code = (err as { code?: string })?.code || ''
    const needsExternalBrowser =
      isEmbeddedFrame() ||
      code === 'auth/popup-blocked' ||
      code === 'auth/popup-closed-by-user' ||
      code === 'auth/cancelled-popup-request' ||
      code === 'auth/unauthorized-domain'
    return {
      user: null,
      needsExternalBrowser,
      errorCode: code,
      message: err instanceof Error ? err.message : String(err),
    }
  }
}

export async function signOutGoogleAccount(): Promise<void> {
  await signOut(firebaseAuth)
}

export function subscribeAuthState(cb: (user: User | null) => void): Unsubscribe {
  return onAuthStateChanged(firebaseAuth, cb)
}

export interface CloudUserConfigSnapshot {
  settingsPatch: Partial<WebAppSettings>
  updatedAtIso: string | null
  createdAtRaw: Timestamp | null
}

function parseJsonSafe<T>(raw: unknown, fallback: T): T {
  if (typeof raw !== 'string' || !raw.trim()) return fallback
  try {
    return JSON.parse(raw) as T
  } catch {
    return fallback
  }
}

function sanitizeHttpsUrl(raw: string): string {
  const normalized = normalizeSupabaseUrl(raw).slice(0, 512)
  if (!normalized) return ''
  return /^https:\/\/[^\s]+$/.test(normalized) ? normalized : ''
}

export function subscribeUserCloudConfig(
  uid: string,
  onData: (snapshot: CloudUserConfigSnapshot | null) => void,
  onError: (err: Error) => void
): Unsubscribe {
  const path = `userConfigs/${uid}`
  const ref = doc(firestoreDb, 'userConfigs', uid)
  return onSnapshot(
    ref,
    (snap) => {
      if (!snap.exists()) {
        onData(null)
        return
      }
      const d = snap.data()
      const keys = parseJsonSafe<GeminiAPIKeyEntry[]>(d.geminiKeyEntriesJson, [])
      const templates = parseJsonSafe<ZaloQuickTemplate[]>(d.zaloTemplatesJson, DEFAULT_ZALO_TEMPLATES)
      const updatedTs = d.updatedAt as Timestamp | undefined
      const createdTs = (d.createdAt as Timestamp | undefined) ?? null
      onData({
        settingsPatch: {
          supabaseUrl: typeof d.supabaseUrl === 'string' ? d.supabaseUrl : '',
          supabaseAnonKey: typeof d.supabaseAnonKey === 'string' ? d.supabaseAnonKey : '',
          cloudSyncEnabled: Boolean(d.cloudSyncEnabled),
          geminiKeyEntries: Array.isArray(keys) ? keys : [],
          zaloTemplates: Array.isArray(templates) && templates.length > 0 ? templates : DEFAULT_ZALO_TEMPLATES,
          dailyOrderGoal: typeof d.dailyOrderGoal === 'number' ? d.dailyOrderGoal : 25,
          estimatedBonusPerOrder: typeof d.estimatedBonusPerOrder === 'number' ? d.estimatedBonusPerOrder : 5000,
          openingChangeFund: typeof d.openingChangeFund === 'number' ? d.openingChangeFund : 200000,
          theme: d.theme === 'dark' ? 'dark' : 'light',
        },
        updatedAtIso: updatedTs?.toDate ? updatedTs.toDate().toISOString() : null,
        createdAtRaw: createdTs,
      })
    },
    (err) => {
      try {
        handleFirestoreError(err, 'get', path)
      } catch (wrapped) {
        onError(wrapped instanceof Error ? wrapped : new Error(String(wrapped)))
      }
    }
  )
}

export async function saveUserCloudConfig(uid: string, settings: WebAppSettings): Promise<void> {
  const path = `userConfigs/${uid}`
  const ref = doc(firestoreDb, 'userConfigs', uid)
  const keysJson = JSON.stringify(settings.geminiKeyEntries.slice(0, 30)).slice(0, 16384)
  const templatesJson = JSON.stringify(settings.zaloTemplates.slice(0, 40)).slice(0, 32768)
  const cleanSupabaseUrl = sanitizeHttpsUrl(settings.supabaseUrl)
  const cleanSupabaseKeyVal = cleanSupabaseKey(settings.supabaseAnonKey).slice(0, 2048)

  try {
    const existing = await getDoc(ref)
    const createdAtValue =
      existing.exists() && existing.data()?.createdAt ? existing.data().createdAt : serverTimestamp()

    await setDoc(ref, {
      ownerId: uid,
      supabaseUrl: cleanSupabaseUrl,
      supabaseAnonKey: cleanSupabaseKeyVal,
      cloudSyncEnabled: Boolean(cleanSupabaseUrl && cleanSupabaseKeyVal),
      geminiKeyEntriesJson: keysJson,
      zaloTemplatesJson: templatesJson,
      dailyOrderGoal: Math.max(0, Math.min(500, Math.round(settings.dailyOrderGoal || 0))),
      estimatedBonusPerOrder: Math.max(0, Math.min(1_000_000, Math.round(settings.estimatedBonusPerOrder || 0))),
      openingChangeFund: Math.max(0, Math.min(50_000_000, Math.round(settings.openingChangeFund || 0))),
      theme: settings.theme === 'dark' ? 'dark' : 'light',
      createdAt: createdAtValue,
      updatedAt: serverTimestamp(),
    })
  } catch (err) {
    handleFirestoreError(err, 'write', path)
  }
}
