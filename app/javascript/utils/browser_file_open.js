// Shared bridge from a browser File (Web File Handling launch, picker, or drop)
// to the server upload endpoint. Chromium launches supply a FileSystemFileHandle
// whose File has a name and contents but no OS path, so contents are uploaded
// and the server opens a contents-only document. Keep extensions in lockstep
// with Document.supported_file? on the server.

export const SUPPORTED_EXTENSIONS = [".md", ".markdown", ".mdx", ".html", ".htm", ".org"]

export function supportedBrowserFile(file) {
  if (!file || !file.name) return false

  const name = file.name.toLowerCase()
  return SUPPORTED_EXTENSIONS.some((extension) => name.endsWith(extension))
}

export async function openBrowserFile(file) {
  if (!supportedBrowserFile(file)) {
    throw new Error(`Unsupported file type: ${file?.name ?? "unknown file"}`)
  }

  const formData = new FormData()
  formData.append("file", file)

  const token = document.querySelector('meta[name="csrf-token"]')?.content
  const response = await fetch("/documents/upload", {
    method: "POST",
    headers: {
      "Accept": "application/json",
      ...(token ? { "X-CSRF-Token": token } : {})
    },
    body: formData
  })

  const data = await response.json().catch(() => ({}))
  if (!response.ok || !data.url) {
    throw new Error(data.error || "Unable to open file")
  }

  if (window.Turbo) {
    window.Turbo.visit(data.url)
  } else {
    window.location.href = data.url
  }

  return data
}

export function setupLaunchQueue() {
  if (!("launchQueue" in window)) return

  window.launchQueue.setConsumer(async (launchParams) => {
    const handle = launchParams.files?.[0]
    if (!handle) return

    try {
      const file = await handle.getFile()
      await openBrowserFile(file)
    } catch (error) {
      console.error(error)
      window.alert(error.message || "Unable to open file")
    }
  })
}
