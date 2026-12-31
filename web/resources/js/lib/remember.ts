// "Stay unlocked on this device": the master key is kept in IndexedDB, sealed by a
// WebCrypto key the page cannot export, so a copy of the database alone is useless.

const DB = 'sift'
const STORE = 'vault'

function store(mode: IDBTransactionMode): Promise<IDBObjectStore> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB, 1)
    request.onupgradeneeded = () => request.result.createObjectStore(STORE)
    request.onsuccess = () => resolve(request.result.transaction(STORE, mode).objectStore(STORE))
    request.onerror = () => reject(request.error)
  })
}

function done<T>(request: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  })
}

type Saved = { account: string; wrapping: CryptoKey; iv: Uint8Array<ArrayBuffer>; sealed: ArrayBuffer }

export async function remember(account: string, key: Uint8Array): Promise<void> {
  const wrapping = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt'])
  const iv = crypto.getRandomValues(new Uint8Array(12))
  const sealed = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, wrapping, new Uint8Array(key))
  await done((await store('readwrite')).put({ account, wrapping, iv, sealed } satisfies Saved, 'key'))
}

export async function remembered(account: string): Promise<Uint8Array | null> {
  try {
    const saved = (await done((await store('readonly')).get('key'))) as Saved | undefined
    if (!saved || saved.account !== account) return null
    return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: saved.iv }, saved.wrapping, saved.sealed))
  } catch {
    return null
  }
}

export async function forget(): Promise<void> {
  try {
    await done((await store('readwrite')).delete('key'))
  } catch {
    // Nothing was saved, or the browser has no storage to clear.
  }
}

export async function isRemembered(account: string): Promise<boolean> {
  return (await remembered(account)) !== null
}
