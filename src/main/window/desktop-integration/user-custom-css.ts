import { watch, type FSWatcher } from 'node:fs'
import { lstat, readFile } from 'node:fs/promises'
import { homedir } from 'node:os'
import { basename, dirname, join } from 'node:path'

export const USER_CUSTOM_CSS_MAX_BYTES = 512 * 1024

export type UserCustomCssSnapshot = {
  css: string | null
  path: string
}

export function getUserCustomCssPath(): string {
  const override = process.env.ORCA_CUSTOM_CSS_PATH?.trim()
  if (override) {
    return override
  }
  return join(homedir(), '.orca', 'custom.css')
}

/** Reads ~/.orca/custom.css asynchronously with a size cap; returns null when absent or invalid. */
export async function readUserCustomCss(
  cssPath: string = getUserCustomCssPath()
): Promise<UserCustomCssSnapshot> {
  try {
    const info = await lstat(cssPath)
    if (!info.isFile() || info.size === 0 || info.size > USER_CUSTOM_CSS_MAX_BYTES) {
      return { css: null, path: cssPath }
    }
    const content = await readFile(cssPath, 'utf8')
    return { css: content.trim().length > 0 ? content : null, path: cssPath }
  } catch {
    return { css: null, path: cssPath }
  }
}

/** Watches ~/.orca for changes to custom.css and notifies listeners with a short debounce. */
export function watchUserCustomCss(
  onChanged: (snapshot: UserCustomCssSnapshot) => void,
  cssPath: string = getUserCustomCssPath()
): () => void {
  const dir = dirname(cssPath)
  const targetName = basename(cssPath).toLowerCase()
  let watcher: FSWatcher | null = null
  let timer: ReturnType<typeof setTimeout> | null = null
  let disposed = false

  const emitLatest = (): void => {
    if (disposed) {
      return
    }
    void readUserCustomCss(cssPath).then((snapshot) => {
      if (!disposed) {
        onChanged(snapshot)
      }
    })
  }

  const scheduleEmit = (): void => {
    if (disposed) {
      return
    }
    if (timer !== null) {
      clearTimeout(timer)
    }
    timer = setTimeout(() => {
      timer = null
      emitLatest()
    }, 120)
  }

  try {
    watcher = watch(dir, (_eventType, filename) => {
      if (!filename || filename.toString().toLowerCase() === targetName) {
        scheduleEmit()
      }
    })
    watcher.on('error', () => {
      // Directory removal or transient OS watcher errors must never crash main.
    })
  } catch {
    // Missing ~/.orca directory on first launch is normal; skip watching quietly.
  }

  return () => {
    disposed = true
    if (timer !== null) {
      clearTimeout(timer)
      timer = null
    }
    watcher?.close()
    watcher = null
  }
}
