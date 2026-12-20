const MAX_OUTLINE_DEPTH = 16
const MAX_OUTLINE_ENTRIES = 2000

async function resolveDestinationPage(pdfDocument, dest) {
  let explicit = dest
  if (typeof dest === "string") explicit = await pdfDocument.getDestination(dest)
  if (!Array.isArray(explicit) || explicit.length === 0) return null

  const ref = explicit[0]
  const page = typeof ref === "number"
    ? ref + 1
    : (ref == null ? null : (await pdfDocument.getPageIndex(ref)) + 1)

  return Number.isInteger(page) && page >= 1 && page <= pdfDocument.numPages ? page : null
}

export async function extractPdfOutline(pdfDocument) {
  const outline = await pdfDocument.getOutline()
  if (!outline || outline.length === 0) return []

  const entries = []
  const walk = async (items, level) => {
    if (level > MAX_OUTLINE_DEPTH || entries.length >= MAX_OUTLINE_ENTRIES) return
    for (const item of items) {
      if (entries.length >= MAX_OUTLINE_ENTRIES) return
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
