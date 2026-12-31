/* tslint:disable */
/* eslint-disable */

export function generateMasterKey(): Uint8Array;

export function generateShareKey(): Uint8Array;

export function openItem(key: Uint8Array | number[], account: string, meeting: string, part: string, sealed: Uint8Array | number[]): Uint8Array;

export function openShare(key: Uint8Array | number[], share_id: string, sealed: Uint8Array | number[]): Uint8Array;

export function openShareOwner(key: Uint8Array | number[], account: string, share_id: string, sealed: Uint8Array | number[]): Uint8Array;

export function sealForServer(public_key: Uint8Array | number[], data: Uint8Array | number[]): Uint8Array;

export function sealItem(key: Uint8Array | number[], account: string, meeting: string, part: string, data: Uint8Array | number[]): Uint8Array;

export function sealShare(key: Uint8Array | number[], share_id: string, data: Uint8Array | number[]): Uint8Array;

export function sealShareOwner(key: Uint8Array | number[], account: string, share_id: string, data: Uint8Array | number[]): Uint8Array;

export function unwrapMasterKey(wrap_json: string, passphrase: string): Uint8Array;

export function wrapMasterKey(key: Uint8Array | number[], passphrase: string, generation: number): string;

export type InitInput = RequestInfo | URL | Response | BufferSource | WebAssembly.Module;

export interface InitOutput {
    readonly memory: WebAssembly.Memory;
    readonly generateMasterKey: () => [number, number];
    readonly generateShareKey: () => [number, number];
    readonly openItem: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number, i: number, j: number) => [number, number, number, number];
    readonly openShare: (a: number, b: number, c: number, d: number, e: number, f: number) => [number, number, number, number];
    readonly openShareOwner: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number) => [number, number, number, number];
    readonly sealForServer: (a: number, b: number, c: number, d: number) => [number, number, number, number];
    readonly sealItem: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number, i: number, j: number) => [number, number, number, number];
    readonly sealShare: (a: number, b: number, c: number, d: number, e: number, f: number) => [number, number, number, number];
    readonly sealShareOwner: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number) => [number, number, number, number];
    readonly unwrapMasterKey: (a: number, b: number, c: number, d: number) => [number, number, number, number];
    readonly wrapMasterKey: (a: number, b: number, c: number, d: number, e: number) => [number, number, number, number];
    readonly __wbindgen_exn_store: (a: number) => void;
    readonly __externref_table_alloc: () => number;
    readonly __wbindgen_externrefs: WebAssembly.Table;
    readonly __wbindgen_free: (a: number, b: number, c: number) => void;
    readonly __wbindgen_malloc: (a: number, b: number) => number;
    readonly __wbindgen_realloc: (a: number, b: number, c: number, d: number) => number;
    readonly __externref_table_dealloc: (a: number) => void;
    readonly __wbindgen_start: () => void;
}

export type SyncInitInput = BufferSource | WebAssembly.Module;

/**
 * Instantiates the given `module`, which can either be bytes or
 * a precompiled `WebAssembly.Module`.
 *
 * @param {{ module: SyncInitInput }} module - Passing `SyncInitInput` directly is deprecated.
 *
 * @returns {InitOutput}
 */
export function initSync(module: { module: SyncInitInput } | SyncInitInput): InitOutput;

/**
 * If `module_or_path` is {RequestInfo} or {URL}, makes a request and
 * for everything else, calls `WebAssembly.instantiate` directly.
 *
 * @param {{ module_or_path: InitInput | Promise<InitInput> }} module_or_path - Passing `InitInput` directly is deprecated.
 *
 * @returns {Promise<InitOutput>}
 */
export default function __wbg_init (module_or_path?: { module_or_path: InitInput | Promise<InitInput> } | InitInput | Promise<InitInput>): Promise<InitOutput>;
