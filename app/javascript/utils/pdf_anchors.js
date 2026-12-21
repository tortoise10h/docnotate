export const PDF_HIGHLIGHT_COLORS = ["green", "yellow", "blue", "red", "violet"]
export const PAGE_BLOCK_PATTERN = /^page-(\d+)$/

export function collapseWhitespace(text) {
  return (text || "").replace(/\s+/g, " ").trim()
}

export function compactText(text) {
  return (text || "").replace(/\s+/g, "")
}

export function pageNumberOf(blockId) {
  const match = PAGE_BLOCK_PATTERN.exec(blockId || "")
  return match ? Number(match[1]) : null
}

export function parseAnchorData(value) {
  if (!value) return null
  if (typeof value === "string") {
    try {
      return JSON.parse(value)
    } catch {
      return null
    }
  }
  return typeof value === "object" ? value : null
}

export function anchorRects(comment) {
  const data = parseAnchorData(comment?.anchor_data)
  if (!data || !Array.isArray(data.rects)) return []
  return data.rects
    .filter(rect => rect && ["page", "x", "y", "w", "h"].every(key => Number.isFinite(Number(rect[key]))))
    .map(rect => ({
      page: Number(rect.page),
      x: Number(rect.x),
      y: Number(rect.y),
      w: Number(rect.w),
      h: Number(rect.h)
    }))
}

export function firstRect(comment) {
  if (Array.isArray(comment?.rects) && comment.rects.length > 0) return comment.rects[0]
  return anchorRects(comment)[0] || null
}

export function commentPageNumber(comment) {
  return firstRect(comment)?.page ?? pageNumberOf(comment?.start_block_id) ?? null
}

export function normalizeRects(rawRects, pageEl, pageNumber) {
  const box = pageEl.getBoundingClientRect()
  if (box.width <= 0 || box.height <= 0) return []

  const normalized = rawRects
    .filter(rect => rect.width > 1 && rect.height > 1)
    .map(rect => {
      let x = (rect.left - box.left) / box.width
      let y = (rect.top - box.top) / box.height
      let w = rect.width / box.width
      let h = rect.height / box.height
      const padY = h * 0.12
      y -= padY
      h += padY * 2
      x = Math.max(0, Math.min(1, x))
      y = Math.max(0, Math.min(1, y))
      w = Math.min(w, 1 - x)
      h = Math.min(h, 1 - y)
      return {
        x: Number(x.toFixed(5)),
        y: Number(y.toFixed(5)),
        w: Number(w.toFixed(5)),
        h: Number(h.toFixed(5))
      }
    })
    .filter(rect => rect.w > 0.002 && rect.h > 0.002)

  return mergeLineRects(normalized).map(rect => ({ page: pageNumber, ...rect }))
}

export function mergeLineRects(rects) {
  const sorted = rects.slice().sort((a, b) => a.y - b.y || a.x - b.x)
  const merged = []
  for (const rect of sorted) {
    const last = merged[merged.length - 1]
    const sameLine = last &&
      Math.abs(last.y - rect.y) < 0.006 &&
      Math.abs(last.h - rect.h) < 0.006 &&
      rect.x - (last.x + last.w) < 0.02 &&
      rect.x >= last.x - 0.005
    if (sameLine) {
      const right = Math.max(last.x + last.w, rect.x + rect.w)
      last.w = Number((right - last.x).toFixed(5))
      last.h = Number(Math.max(last.h, rect.h).toFixed(5))
    } else {
      merged.push({ ...rect })
    }
  }
  return merged
}

export function rectsFromRange(range, pageEl, pageNumber) {
  return normalizeRects(Array.from(range.getClientRects()), pageEl, pageNumber)
}

function pageTextRoot(pageEl) {
  return pageEl.querySelector(".pdf-viewer__text-layer") || pageEl
}

export function buildPageTextIndex(pageEl) {
  const root = pageTextRoot(pageEl)
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false)
  const chars = []
  let node
  while ((node = walker.nextNode()) !== null) {
    if (node.parentElement?.closest(".endOfContent")) continue
    const text = node.textContent || ""
    for (let i = 0; i < text.length; i++) {
      chars.push({ node, offset: i, ch: text[i] })
    }
  }
  let compact = ""
  const compactToFull = []
  chars.forEach((entry, index) => {
    if (/\s/.test(entry.ch)) return
    compact += entry.ch
    compactToFull.push(index)
  })
  return { chars, compact, compactToFull }
}

function contextScore(index, position, targetLength, prefixCompact, postfixCompact) {
  if (!prefixCompact && !postfixCompact) return 0
  const before = index.compact.slice(Math.max(0, position - 60), position)
  const after = index.compact.slice(position + targetLength, position + targetLength + 60)
  let score = 0
  if (prefixCompact) {
    const tail = prefixCompact.slice(-24)
    if (tail && before.endsWith(tail)) score += 2
    else if (tail && before.includes(tail)) score += 1
  }
  if (postfixCompact) {
    const head = postfixCompact.slice(0, 24)
    if (head && after.startsWith(head)) score += 2
    else if (head && after.includes(head)) score += 1
  }
  return score
}

export function locateQuoteInPage(pageEl, quote, pageNumber, { prefixText = "", postfixText = "", maxMatches = 20 } = {}) {
  const index = buildPageTextIndex(pageEl)
  const target = compactText(quote)
  if (!index.compact || !target) return null

  const prefixCompact = compactText(prefixText)
  const postfixCompact = compactText(postfixText)
  const candidates = []
  let from = 0
  while (candidates.length < maxMatches) {
    const position = index.compact.indexOf(target, from)
    if (position === -1) break
    candidates.push({ position, score: contextScore(index, position, target.length, prefixCompact, postfixCompact) })
    from = position + 1
  }
  if (candidates.length === 0) return null

  let pool = candidates
  if (prefixCompact || postfixCompact) {
    const bestScore = Math.max(...candidates.map(candidate => candidate.score))
    if (bestScore > 0) pool = candidates.filter(candidate => candidate.score === bestScore)
  }
  if (pool.length !== 1) return null

  const { position } = pool[0]
  const startFull = index.compactToFull[position]
  const endFull = index.compactToFull[position + target.length - 1]
  if (startFull === undefined || endFull === undefined) return null

  const start = index.chars[startFull]
  const end = index.chars[endFull]
  const range = document.createRange()
  range.setStart(start.node, start.offset)
  range.setEnd(end.node, end.offset + 1)
  const rects = rectsFromRange(range, pageEl, pageNumber)
  return rects.length > 0 ? rects : null
}

function resolveTextNode(container, offset, preferStart) {
  if (container.nodeType === Node.TEXT_NODE) return { node: container, offset }
  const child = preferStart ? container.childNodes[offset] : container.childNodes[offset - 1]
  if (!child) return null
  const walker = document.createTreeWalker(child, NodeFilter.SHOW_TEXT, null, false)
  if (preferStart) {
    const node = walker.nextNode()
    return node ? { node, offset: 0 } : null
  }
  let last = null
  let node
  while ((node = walker.nextNode()) !== null) last = node
  return last ? { node: last, offset: last.textContent.length } : null
}

function offsetWithinElement(root, container, offset, preferStart) {
  const resolved = resolveTextNode(container, offset, preferStart)
  if (!resolved) return 0
  if (!root.contains(resolved.node)) return resolved.offset

  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false)
  let total = 0
  let node
  while ((node = walker.nextNode()) !== null) {
    if (node.parentElement?.closest(".endOfContent")) continue
    if (node === resolved.node) return total + resolved.offset
    total += node.textContent.length
  }
  return resolved.offset
}

export function computePageOffsets(range, startPageEl, endPageEl) {
  return {
    startOffset: offsetWithinElement(pageTextRoot(startPageEl), range.startContainer, range.startOffset, true),
    endOffset: offsetWithinElement(pageTextRoot(endPageEl), range.endContainer, range.endOffset, false)
  }
}

function collectAdjacentText(root, targetNode, offset, length, direction) {
  if (!root || !targetNode) return ""
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null, false)
  const nodes = []
  let node
  while ((node = walker.nextNode()) !== null) {
    if (node.parentElement?.closest(".endOfContent")) continue
    nodes.push(node)
  }

  const index = nodes.indexOf(targetNode)
  if (index === -1) return ""

  if (direction === "before") {
    let acc = (targetNode.textContent || "").slice(0, offset)
    for (let i = index - 1; i >= 0 && acc.length < length; i--) {
      acc = (nodes[i].textContent || "") + acc
    }
    return acc.slice(-length).trimStart()
  }

  let acc = (targetNode.textContent || "").slice(offset)
  for (let i = index + 1; i < nodes.length && acc.length < length; i++) {
    acc += nodes[i].textContent || ""
  }
  return acc.slice(0, length).trimEnd()
}

export function extractContext(range, startPageEl = null, endPageEl = null, length = 50) {
  if (typeof startPageEl === "number") {
    length = startPageEl
    startPageEl = null
    endPageEl = null
  }

  const startResolved = resolveTextNode(range.startContainer, range.startOffset, true)
  const endResolved = resolveTextNode(range.endContainer, range.endOffset, false)

  let prefixText = ""
  if (startResolved) {
    const startRoot = startPageEl ? pageTextRoot(startPageEl) : null
    if (startRoot && startRoot.contains(startResolved.node)) {
      prefixText = collectAdjacentText(startRoot, startResolved.node, startResolved.offset, length, "before")
    } else {
      const text = startResolved.node.textContent || ""
      prefixText = text.slice(Math.max(0, startResolved.offset - length), startResolved.offset).trimStart()
    }
  }

  let postfixText = ""
  if (endResolved) {
    const endRoot = endPageEl ? pageTextRoot(endPageEl) : null
    if (endRoot && endRoot.contains(endResolved.node)) {
      postfixText = collectAdjacentText(endRoot, endResolved.node, endResolved.offset, length, "after")
    } else {
      const text = endResolved.node.textContent || ""
      postfixText = text.slice(endResolved.offset, endResolved.offset + length).trimEnd()
    }
  }

  return { prefixText, postfixText }
}

export function readingOrder(comments) {
  return comments.slice().sort((a, b) => {
    const rectA = firstRect(a)
    const rectB = firstRect(b)
    const pageA = rectA?.page ?? pageNumberOf(a.start_block_id) ?? Number.MAX_SAFE_INTEGER
    const pageB = rectB?.page ?? pageNumberOf(b.start_block_id) ?? Number.MAX_SAFE_INTEGER
    return pageA - pageB ||
      (rectA?.y ?? 0) - (rectB?.y ?? 0) ||
      (rectA?.x ?? 0) - (rectB?.x ?? 0) ||
      (a.id ?? 0) - (b.id ?? 0)
  })
}

export function findCommentAtPoint(comments, pageNumber, x, y) {
  const hits = []
  for (const comment of comments) {
    const rects = Array.isArray(comment.rects) ? comment.rects : anchorRects(comment)
    for (const rect of rects) {
      if (rect.page !== pageNumber) continue
      if (x >= rect.x - 0.002 && x <= rect.x + rect.w + 0.002 && y >= rect.y - 0.003 && y <= rect.y + rect.h + 0.003) {
        hits.push({ comment, rect })
        break
      }
    }
  }
  hits.sort((a, b) => (b.comment.id ?? 0) - (a.comment.id ?? 0))
  return hits[0] || null
}

export function highlightColorFor(comment) {
  const color = comment?.highlight_color
  return PDF_HIGHLIGHT_COLORS.includes(color) ? color : "green"
}
