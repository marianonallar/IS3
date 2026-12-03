// Utilidades compartidas por los specs E2E

/** Escapa un texto para usarlo dentro de una RegExp (p. ej. el nombre de un curso). */
export const escapeRegex = (s: string): string =>
  s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
