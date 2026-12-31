import init, * as seal from '../seal/pkg/sift_seal.js'
import wasmUrl from '../seal/pkg/sift_seal_bg.wasm?url'

/** The functions of the seal crate, as built for the browser. */
export type Seal = Pick<
  typeof seal,
  | 'generateShareKey'
  | 'wrapMasterKey'
  | 'unwrapMasterKey'
  | 'openItem'
  | 'sealShare'
  | 'openShare'
  | 'sealShareOwner'
  | 'openShareOwner'
  | 'sealForServer'
>

let loading: Promise<Seal> | undefined

export function loadSeal(): Promise<Seal> {
  loading ??= init({ module_or_path: wasmUrl }).then(() => seal)
  return loading
}
