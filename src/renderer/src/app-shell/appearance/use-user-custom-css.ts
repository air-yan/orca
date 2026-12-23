import { useEffect, useSyncExternalStore } from 'react'
import type { ITheme } from '@xterm/xterm'
import { HEX_COLOR_RE } from '../../../../shared/color/color-validation'
import { syncTitleBarOverlayColors } from '../chrome/sync-title-bar-overlay-colors'
import { USER_CUSTOM_CSS_STYLE_ID, useUserCustomCssOptics } from './use-user-custom-css-optics'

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

function hasUserCustomCss(): boolean {
  return (
    typeof document !== 'undefined' && document.getElementById(USER_CUSTOM_CSS_STYLE_ID) !== null
  )
}

function applyUserCustomCss(css: string | null): void {
  const existing = document.getElementById(USER_CUSTOM_CSS_STYLE_ID)
  if (!css) {
    if (!existing) {
      return
    }
    existing.remove()
    emitChange()
    syncTitleBarOverlayColors()
    return
  }
  const styleEl = existing instanceof HTMLStyleElement ? existing : document.createElement('style')
  styleEl.id = USER_CUSTOM_CSS_STYLE_ID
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
    syncTitleBarOverlayColors()
  }
}

export const applyUserCustomCssForTest = applyUserCustomCss

export function useUserCustomCssRevision(): number {
  return useSyncExternalStore(subscribe, getSnapshot, getSnapshot)
}

type HexTerminalThemeKey =
  | 'background'
  | 'foreground'
  | 'cursor'
  | 'cursorAccent'
  | 'black'
  | 'red'
  | 'green'
  | 'yellow'
  | 'blue'
  | 'magenta'
  | 'cyan'
  | 'white'
  | 'brightBlack'
  | 'brightRed'
  | 'brightGreen'
  | 'brightYellow'
  | 'brightBlue'
  | 'brightMagenta'
  | 'brightCyan'
  | 'brightWhite'

type CssColorTerminalThemeKey =
  | 'selectionBackground'
  | 'selectionForeground'
  | 'selectionInactiveBackground'

export type UserCustomCssTerminalOverrides = Partial<
  Pick<ITheme, HexTerminalThemeKey | CssColorTerminalThemeKey>
>

const HEX_TERMINAL_OVERRIDE_VARS: readonly (readonly [string, HexTerminalThemeKey])[] = [
  ['--orca-terminal-background', 'background'],
  ['--orca-terminal-foreground', 'foreground'],
  ['--orca-terminal-cursor', 'cursor'],
  ['--orca-terminal-cursor-accent', 'cursorAccent'],
  ['--orca-terminal-black', 'black'],
  ['--orca-terminal-red', 'red'],
  ['--orca-terminal-green', 'green'],
  ['--orca-terminal-yellow', 'yellow'],
  ['--orca-terminal-blue', 'blue'],
  ['--orca-terminal-magenta', 'magenta'],
  ['--orca-terminal-cyan', 'cyan'],
  ['--orca-terminal-white', 'white'],
  ['--orca-terminal-bright-black', 'brightBlack'],
  ['--orca-terminal-bright-red', 'brightRed'],
  ['--orca-terminal-bright-green', 'brightGreen'],
  ['--orca-terminal-bright-yellow', 'brightYellow'],
  ['--orca-terminal-bright-blue', 'brightBlue'],
  ['--orca-terminal-bright-magenta', 'brightMagenta'],
  ['--orca-terminal-bright-cyan', 'brightCyan'],
  ['--orca-terminal-bright-white', 'brightWhite']
]

const CSS_COLOR_TERMINAL_OVERRIDE_VARS: readonly (readonly [string, CssColorTerminalThemeKey])[] = [
  ['--orca-terminal-selection-background', 'selectionBackground'],
  ['--orca-terminal-selection-foreground', 'selectionForeground'],
  ['--orca-terminal-selection-inactive-background', 'selectionInactiveBackground']
]

/**
 * Optional terminal palette overrides declared in ~/.orca/custom.css so xterm
 * canvas panes (and full 16-color ANSI TUIs) match a custom shell palette seamlessly.
 */
export function readUserCustomCssTerminalOverrides(): UserCustomCssTerminalOverrides | null {
  if (!hasUserCustomCss()) {
    return null
  }
  const styles = window.getComputedStyle(document.documentElement)
  const overrides: UserCustomCssTerminalOverrides = {}

  for (const [cssVar, themeKey] of HEX_TERMINAL_OVERRIDE_VARS) {
    const raw = styles.getPropertyValue(cssVar).trim()
    if (HEX_COLOR_RE.test(raw)) {
      overrides[themeKey] = raw.startsWith('#') ? raw : `#${raw}`
    }
  }

  for (const [cssVar, themeKey] of CSS_COLOR_TERMINAL_OVERRIDE_VARS) {
    const raw = styles.getPropertyValue(cssVar).trim()
    if (raw.length > 0) {
      overrides[themeKey] = raw
    }
  }

  return Object.keys(overrides).length > 0 ? overrides : null
}

/** Loads ~/.orca/custom.css after main.css, hot-reloads on save, and enables opt-in pointer optics. */
export function useUserCustomCss(): void {
  const customCssRevision = useUserCustomCssRevision()
  useUserCustomCssOptics(customCssRevision)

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

  // Why: child terminal effects can run before App's useAppThemePaint toggles `html.dark`.
  // Observing dark-class flips while custom CSS is mounted ensures xterm re-reads mode-scoped tokens.
  useEffect(() => {
    if (!hasUserCustomCss() || typeof MutationObserver === 'undefined') {
      return
    }
    const root = document.documentElement
    let lastDark = root.classList.contains('dark')
    const observer = new MutationObserver(() => {
      const nextDark = root.classList.contains('dark')
      if (nextDark !== lastDark) {
        lastDark = nextDark
        emitChange()
        syncTitleBarOverlayColors()
      }
    })
    observer.observe(root, { attributes: true, attributeFilter: ['class'] })
    return () => {
      observer.disconnect()
    }
  }, [customCssRevision])
}
