// @vitest-environment happy-dom
import { afterEach, describe, expect, it } from 'vitest'
import {
  applyUserCustomCssForTest,
  readUserCustomCssTerminalOverrides
} from './use-user-custom-css'

afterEach(() => {
  applyUserCustomCssForTest(null)
  document.documentElement.style.removeProperty('--orca-terminal-background')
  document.documentElement.style.removeProperty('--orca-terminal-foreground')
  document.documentElement.style.removeProperty('--orca-terminal-cursor')
  document.documentElement.style.removeProperty('--orca-terminal-selection-background')
})

describe('use-user-custom-css', () => {
  it('mounts, updates, and removes the user custom CSS style tag cleanly', () => {
    applyUserCustomCssForTest(':root { --radius: 0.75rem; }')
    const el = document.getElementById('orca-user-custom-css')
    expect(el).toBeInstanceOf(HTMLStyleElement)
    expect(el?.textContent).toBe(':root { --radius: 0.75rem; }')

    applyUserCustomCssForTest(':root { --radius: 1rem; }')
    expect(document.getElementById('orca-user-custom-css')?.textContent).toBe(
      ':root { --radius: 1rem; }'
    )

    applyUserCustomCssForTest(null)
    expect(document.getElementById('orca-user-custom-css')).toBeNull()
  })

  it('ignores terminal override variables when no user custom CSS is active', () => {
    document.documentElement.style.setProperty('--orca-terminal-background', '#0e1017')
    expect(readUserCustomCssTerminalOverrides()).toBeNull()
  })

  it('reads valid hex terminal overrides and ignores invalid hex values when active', () => {
    applyUserCustomCssForTest(':root {}')
    document.documentElement.style.setProperty('--orca-terminal-background', '#0e1017')
    document.documentElement.style.setProperty('--orca-terminal-foreground', 'not-a-hex')
    document.documentElement.style.setProperty('--orca-terminal-cursor', '#669df6')
    document.documentElement.style.setProperty(
      '--orca-terminal-selection-background',
      'rgba(102, 157, 246, 0.28)'
    )

    expect(readUserCustomCssTerminalOverrides()).toEqual({
      background: '#0e1017',
      cursor: '#669df6',
      selectionBackground: 'rgba(102, 157, 246, 0.28)'
    })
  })
})
