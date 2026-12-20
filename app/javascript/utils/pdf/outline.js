async function resolveDestinationPage(pdfDocument, dest) {
  let explicit = dest
  if (typeof dest === "string") explicit = await pdfDocument.getDestination(dest)
  if (!Array.isArray(explicit) || explicit.length === 0) return null

  const ref = explicit[0]
  if (typeof ref === "number") return ref + 1
  if (ref == null) return null

  const index = await pdfDocument.getPageIndex(ref)
  return Number.isInteger(index) ? index + 1 : null
}

export async function extractPdfOutline(pdfDocument) {
  const outline = await pdfDocument.getOutline()
  if (!outline || outline.length === 0) return []

  const entries = []
  const walk = async (items, level) => {
    for (const item of items) {
      let page = null
      try {
        page = await resolveDestinationPage(pdfDocument, item.dest)
      } catch {
        page = null
      }
      if (page) entries.push({ title: item.title || "Untitled", page, level })
      if (Array.isArray(item.items) && item.items.length > 0) {
        await walk(item.items, level + 1)
      }
    }
  }

  await walk(outline, 1)
  return entries
}
