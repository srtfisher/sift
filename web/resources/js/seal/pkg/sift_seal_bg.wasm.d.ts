/* tslint:disable */
/* eslint-disable */
export const memory: WebAssembly.Memory;
export const generateMasterKey: () => [number, number];
export const generateShareKey: () => [number, number];
export const openItem: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number, i: number, j: number) => [number, number, number, number];
export const openShare: (a: number, b: number, c: number, d: number, e: number, f: number) => [number, number, number, number];
export const openShareOwner: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number) => [number, number, number, number];
export const sealForServer: (a: number, b: number, c: number, d: number) => [number, number, number, number];
export const sealItem: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number, i: number, j: number) => [number, number, number, number];
export const sealShare: (a: number, b: number, c: number, d: number, e: number, f: number) => [number, number, number, number];
export const sealShareOwner: (a: number, b: number, c: number, d: number, e: number, f: number, g: number, h: number) => [number, number, number, number];
export const unwrapMasterKey: (a: number, b: number, c: number, d: number) => [number, number, number, number];
export const wrapMasterKey: (a: number, b: number, c: number, d: number, e: number) => [number, number, number, number];
export const __wbindgen_exn_store: (a: number) => void;
export const __externref_table_alloc: () => number;
export const __wbindgen_externrefs: WebAssembly.Table;
export const __wbindgen_free: (a: number, b: number, c: number) => void;
export const __wbindgen_malloc: (a: number, b: number) => number;
export const __wbindgen_realloc: (a: number, b: number, c: number, d: number) => number;
export const __externref_table_dealloc: (a: number) => void;
export const __wbindgen_start: () => void;
