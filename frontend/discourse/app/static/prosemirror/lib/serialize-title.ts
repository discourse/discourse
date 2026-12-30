/** Writes a link or image title so that none of it is read as markup outside the title. */
export function serializeTitle(title: string | null | undefined): string {
  if (!title) {
    return "";
  }

  const escaped = title.replace(/\n\s*\n/g, "\n").replace(/[\\"[]/g, "\\$&");
  return ` "${escaped}"`;
}
