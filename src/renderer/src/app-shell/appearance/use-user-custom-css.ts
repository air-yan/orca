import { useEffect, useSyncExternalStore } from 'react'
import type { ITheme } from '@xterm/xterm'
import { HEX_COLOR_RE } from '../../../../shared/color/color-validation'

const STYLE_ELEMENT_ID = 'orca-user-custom-css'

let revision = 0
const listeners = new Set<() => void>()

function emitChange(): void {
  revision += 1
  for (const listener of listeners) {
    listener()
  }
}

function subscribe(listener: () => void): () => void {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

function getSnapshot(): number {
  return revision
}

function applyUserCustomCss(css: string | null): void {
  const existing = document.getElementById(STYLE_ELEMENT_ID)
  if (!css) {
    if (!existing) {
      return
    }
    existing.remove()
    emitChange()
    return
  }
  const styleEl = existing instanceof HTMLStyleElement ? existing : document.createElement('style')
  styleEl.id = STYLE_ELEMENT_ID
  styleEl.dataset.userCustomCss = ''
  const changed = styleEl.textContent !== css || styleEl.parentElement !== document.head
  if (styleEl.textContent !== css) {
    styleEl.textContent = css
  }
  if (styleEl.parentElement !== document.head) {
    document.head.append(styleEl)
  }
  if (changed) {
    emitChange()
  }
}

export const applyUserCustomCssForTest = applyUserCustomCss

export function useUserCustomCssRevision(): number {
  return useSyncExternalStore(subscribe, getSnapshot, getSnapshot)
}

/**
 * Optional terminal palette overrides declared in ~/.orca/custom.css so xterm
 * canvas panes can match a custom shell palette seamlessly:
 *   --orca-terminal-background: #0e1017;
 *   --orca-terminal-foreground: #f1f3f9;
 *   --orca-terminal-cursor: #669df6;
 *   --orca-terminal-selection-background: rgba(102, 157, 246, 0.28);
 */
export function readUserCustomCssTerminalOverrides(): Partial<
  Pick<ITheme, 'background' | 'foreground' | 'cursor' | 'selectionBackground'>
> | null {
  if (typeof document === 'undefined' || !document.getElementById(STYLE_ELEMENT_ID)) {
    return null
  }
  const styles = window.getComputedStyle(document.documentElement)
  const background = styles.getPropertyValue('--orca-terminal-background').trim()
  const foreground = styles.getPropertyValue('--orca-terminal-foreground').trim()
  const cursor = styles.getPropertyValue('--orca-terminal-cursor').trim()
  const selectionBackground = styles.getPropertyValue('--orca-terminal-selection-background').trim()

  const overrides: Partial<
    Pick<ITheme, 'background' | 'foreground' | 'cursor' | 'selectionBackground'>
  > = {}
  if (HEX_COLOR_RE.test(background)) {
    overrides.background = background
  }
  if (HEX_COLOR_RE.test(foreground)) {
    overrides.foreground = foreground
  }
  if (HEX_COLOR_RE.test(cursor)) {
    overrides.cursor = cursor
  }
  if (selectionBackground.length > 0) {
    overrides.selectionBackground = selectionBackground
  }
  return Object.keys(overrides).length > 0 ? overrides : null
}

/** Loads ~/.orca/custom.css after main.css and hot-reloads it on file save. */
export function useUserCustomCss(): void {
  useEffect(() => {
    const bridge = window.api?.customCss
    if (!bridge) {
      return
    }
    let active = true
    void bridge
      .read()
      .then((snapshot) => {
        if (active) {
          applyUserCustomCss(snapshot.css)
        }
      })
      .catch(() => {
        // Ignore IPC teardown during window close.
      })

    const unsubscribe = bridge.onChanged((snapshot) => {
      if (active) {
        applyUserCustomCss(snapshot.css)
      }
    })

    return () => {
      active = false
      unsubscribe()
    }
  }, [])
}
