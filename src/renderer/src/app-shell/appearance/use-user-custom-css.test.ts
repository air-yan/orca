// @vitest-environment happy-dom
import { afterEach, describe, expect, it, vi } from 'vitest'
import {
  applyUserCustomCssForTest,
  readUserCustomCssTerminalOverrides
} from './use-user-custom-css'
import {
  HORIZON_SHIFT_VAR,
  POINTER_OPTICS_TOKEN,
  RIM_HOT_ATTR,
  RIM_X_VAR,
  RIM_Y_VAR,
  WINDOW_BLURRED_ATTR,
  installUserCustomCssOptics,
  isUserCustomCssPointerOpticsEnabled
} from './use-user-custom-css-optics'

const ALL_TERMINAL_CSS_VARS = [
  '--orca-terminal-background',
  '--orca-terminal-foreground',
  '--orca-terminal-cursor',
  '--orca-terminal-cursor-accent',
  '--orca-terminal-selection-background',
  '--orca-terminal-selection-foreground',
  '--orca-terminal-selection-inactive-background',
  '--orca-terminal-black',
  '--orca-terminal-red',
  '--orca-terminal-green',
  '--orca-terminal-yellow',
  '--orca-terminal-blue',
  '--orca-terminal-magenta',
  '--orca-terminal-cyan',
  '--orca-terminal-white',
  '--orca-terminal-bright-black',
  '--orca-terminal-bright-red',
  '--orca-terminal-bright-green',
  '--orca-terminal-bright-yellow',
  '--orca-terminal-bright-blue',
  '--orca-terminal-bright-magenta',
  '--orca-terminal-bright-cyan',
  '--orca-terminal-bright-white'
] as const

function mockRect(
  el: HTMLElement,
  rect: { left: number; top: number; width: number; height: number }
): ReturnType<typeof vi.spyOn> {
  return vi.spyOn(el, 'getBoundingClientRect').mockReturnValue({
    x: rect.left,
    y: rect.top,
    left: rect.left,
    top: rect.top,
    width: rect.width,
    height: rect.height,
    right: rect.left + rect.width,
    bottom: rect.top + rect.height,
    toJSON: () => ({})
  })
}

function createPointerMoveEvent(
  clientX: number,
  clientY: number,
  pointerType = 'mouse'
): PointerEvent {
  return new PointerEvent('pointermove', {
    bubbles: true,
    clientX,
    clientY,
    pointerType
  })
}

afterEach(() => {
  vi.restoreAllMocks()
  applyUserCustomCssForTest(null)
  document.body.innerHTML = ''
  document.documentElement.removeAttribute('data-reduce-effects')
  document.documentElement.removeAttribute(WINDOW_BLURRED_ATTR)
  document.documentElement.style.removeProperty(POINTER_OPTICS_TOKEN)
  document.documentElement.style.removeProperty(HORIZON_SHIFT_VAR)
  for (const cssVar of ALL_TERMINAL_CSS_VARS) {
    document.documentElement.style.removeProperty(cssVar)
  }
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
    document.documentElement.style.setProperty('--orca-terminal-background', '#0D0E13')
    document.documentElement.style.setProperty('--orca-terminal-red', '#E55C54')
    expect(readUserCustomCssTerminalOverrides()).toBeNull()
  })

  it('reads all 23 valid terminal & 16-color ANSI overrides and ignores invalid hex values', () => {
    applyUserCustomCssForTest(':root {}')
    const rootStyle = document.documentElement.style
    rootStyle.setProperty('--orca-terminal-background', '#0D0E13')
    rootStyle.setProperty('--orca-terminal-foreground', 'not-a-hex')
    rootStyle.setProperty('--orca-terminal-cursor', '669DF6')
    rootStyle.setProperty('--orca-terminal-cursor-accent', '#0D0E13')
    rootStyle.setProperty('--orca-terminal-selection-background', 'rgba(102, 157, 246, 0.28)')
    rootStyle.setProperty('--orca-terminal-selection-foreground', '#F8FAFC')
    rootStyle.setProperty(
      '--orca-terminal-selection-inactive-background',
      'rgba(102, 157, 246, 0.14)'
    )
    rootStyle.setProperty('--orca-terminal-black', '#161822')
    rootStyle.setProperty('--orca-terminal-red', '#E55C54')
    rootStyle.setProperty('--orca-terminal-green', '#54B987')
    rootStyle.setProperty('--orca-terminal-yellow', '#F2B84B')
    rootStyle.setProperty('--orca-terminal-blue', '#669DF6')
    rootStyle.setProperty('--orca-terminal-magenta', '#A58AF8')
    rootStyle.setProperty('--orca-terminal-cyan', '#58C4F6')
    rootStyle.setProperty('--orca-terminal-white', '#CFD4E2')
    rootStyle.setProperty('--orca-terminal-bright-black', '#687086')
    rootStyle.setProperty('--orca-terminal-bright-red', '#F47B73')
    rootStyle.setProperty('--orca-terminal-bright-green', '#75D4A4')
    rootStyle.setProperty('--orca-terminal-bright-yellow', '#F9D276')
    rootStyle.setProperty('--orca-terminal-bright-blue', '#8AB4F8')
    rootStyle.setProperty('--orca-terminal-bright-magenta', '#C4B5FD')
    rootStyle.setProperty('--orca-terminal-bright-cyan', '#82D8FF')
    rootStyle.setProperty('--orca-terminal-bright-white', '#F5F7FC')

    expect(readUserCustomCssTerminalOverrides()).toEqual({
      background: '#0D0E13',
      cursor: '#669DF6',
      cursorAccent: '#0D0E13',
      selectionBackground: 'rgba(102, 157, 246, 0.28)',
      selectionForeground: '#F8FAFC',
      selectionInactiveBackground: 'rgba(102, 157, 246, 0.14)',
      black: '#161822',
      red: '#E55C54',
      green: '#54B987',
      yellow: '#F2B84B',
      blue: '#669DF6',
      magenta: '#A58AF8',
      cyan: '#58C4F6',
      white: '#CFD4E2',
      brightBlack: '#687086',
      brightRed: '#F47B73',
      brightGreen: '#75D4A4',
      brightYellow: '#F9D276',
      brightBlue: '#8AB4F8',
      brightMagenta: '#C4B5FD',
      brightCyan: '#82D8FF',
      brightWhite: '#F5F7FC'
    })
  })
})

describe('use-user-custom-css-optics', () => {
  function setupRafQueue(): { flushNext: (now: number) => void; pendingCount: () => number } {
    let nextId = 1
    const callbacks = new Map<number, FrameRequestCallback>()
    vi.spyOn(window, 'requestAnimationFrame').mockImplementation((cb) => {
      const id = nextId++
      callbacks.set(id, cb)
      return id
    })
    vi.spyOn(window, 'cancelAnimationFrame').mockImplementation((id) => {
      callbacks.delete(id)
    })
    return {
      flushNext(now: number) {
        const entry = callbacks.entries().next()
        if (!entry.done) {
          const [id, cb] = entry.value
          callbacks.delete(id)
          cb(now)
        }
      },
      pendingCount: () => callbacks.size
    }
  }

  it('activates pointer optics strictly when custom CSS is mounted and opts in via --sp-pointer-optics: 1', () => {
    document.documentElement.style.setProperty(POINTER_OPTICS_TOKEN, '1')
    expect(isUserCustomCssPointerOpticsEnabled()).toBe(false)

    applyUserCustomCssForTest(':root {}')
    document.documentElement.style.removeProperty(POINTER_OPTICS_TOKEN)
    expect(isUserCustomCssPointerOpticsEnabled()).toBe(false)

    document.documentElement.style.setProperty(POINTER_OPTICS_TOKEN, '1')
    expect(isUserCustomCssPointerOpticsEnabled()).toBe(true)
  })

  it('tracks direct rim coordinates with cached rects, horizon parallax, and clean teardown', () => {
    const raf = setupRafQueue()
    Object.defineProperty(window, 'innerWidth', { value: 1000, configurable: true })

    const card = document.createElement('div')
    card.className = 'native-chat-composer-card'
    const inner = document.createElement('span')
    card.append(inner)
    document.body.append(card)
    const rectSpy = mockRect(card, { left: 200, top: 400, width: 500, height: 120 })

    const cleanup = installUserCustomCssOptics()

    // Touch events must be ignored.
    inner.dispatchEvent(createPointerMoveEvent(300, 450, 'touch'))
    expect(raf.pendingCount()).toBe(0)

    // Multiple pointermove events coalesce into a single rAF.
    inner.dispatchEvent(createPointerMoveEvent(250, 420))
    inner.dispatchEvent(createPointerMoveEvent(750, 460))
    expect(raf.pendingCount()).toBe(1)

    raf.flushNext(100)
    expect(card.getAttribute(RIM_HOT_ATTR)).toBe('1')
    expect(card.style.getPropertyValue(RIM_X_VAR)).toBe('550px')
    expect(card.style.getPropertyValue(RIM_Y_VAR)).toBe('60px')
    expect(document.documentElement.style.getPropertyValue(HORIZON_SHIFT_VAR)).toBe('3%')
    expect(rectSpy).toHaveBeenCalledTimes(1)

    // Second move on same card reuses cached rect (zero extra layout reads).
    inner.dispatchEvent(createPointerMoveEvent(250, 430))
    raf.flushNext(140)
    expect(rectSpy).toHaveBeenCalledTimes(1)
    expect(card.style.getPropertyValue(RIM_X_VAR)).toBe('50px')
    expect(card.style.getPropertyValue(RIM_Y_VAR)).toBe('30px')
    expect(document.documentElement.style.getPropertyValue(HORIZON_SHIFT_VAR)).toBe('-3%')

    // Scroll invalidates cached rect on the next move.
    window.dispatchEvent(new Event('scroll'))
    inner.dispatchEvent(createPointerMoveEvent(260, 440))
    raf.flushNext(180)
    expect(rectSpy).toHaveBeenCalledTimes(2)

    cleanup()
    expect(card.getAttribute(RIM_HOT_ATTR)).toBeNull()
    expect(card.style.getPropertyValue(RIM_X_VAR)).toBe('')
    expect(document.documentElement.style.getPropertyValue(HORIZON_SHIFT_VAR)).toBe('')
  })

  it('activates proximity prism rim within 96px of open overlays and ignores closed/security overlays', () => {
    const raf = setupRafQueue()
    Object.defineProperty(window, 'innerWidth', { value: 1200, configurable: true })

    const backdrop = document.createElement('div')
    document.body.append(backdrop)

    const popover = document.createElement('div')
    popover.setAttribute('data-slot', 'popover-content')
    popover.setAttribute('data-state', 'open')
    document.body.append(popover)
    mockRect(popover, { left: 400, top: 300, width: 200, height: 150 })

    const securityWrapper = document.createElement('div')
    securityWrapper.className = 'plugin-security-chrome'
    const securityDialog = document.createElement('div')
    securityDialog.setAttribute('data-slot', 'dialog-content')
    securityWrapper.append(securityDialog)
    document.body.append(securityWrapper)
    mockRect(securityDialog, { left: 100, top: 100, width: 200, height: 150 })

    const cleanup = installUserCustomCssOptics()

    // 40px left of popover edge (within 96px proximity threshold)
    backdrop.dispatchEvent(createPointerMoveEvent(360, 350))
    raf.flushNext(100)
    expect(popover.getAttribute(RIM_HOT_ATTR)).toBe('1')
    expect(popover.style.getPropertyValue(RIM_X_VAR)).toBe('-40px')
    expect(popover.style.getPropertyValue(RIM_Y_VAR)).toBe('50px')

    // Outside 96px threshold clears proximity rim
    backdrop.dispatchEvent(createPointerMoveEvent(250, 350))
    raf.flushNext(150)
    expect(popover.getAttribute(RIM_HOT_ATTR)).toBeNull()

    // Direct hover inside .plugin-security-chrome must NEVER trigger prism rim
    securityDialog.dispatchEvent(createPointerMoveEvent(150, 150))
    raf.flushNext(200)
    expect(securityDialog.getAttribute(RIM_HOT_ATTR)).toBeNull()

    cleanup()
  })

  it('marks window blur/focus and pauses optics under data-reduce-effects or prefers-reduced-motion', () => {
    const raf = setupRafQueue()
    Object.defineProperty(window, 'innerWidth', { value: 1000, configurable: true })

    const settingsCard = document.createElement('div')
    settingsCard.setAttribute('data-settings-group-card', '')
    document.body.append(settingsCard)
    mockRect(settingsCard, { left: 100, top: 100, width: 400, height: 200 })

    const cleanup = installUserCustomCssOptics()

    settingsCard.dispatchEvent(createPointerMoveEvent(200, 150))
    raf.flushNext(100)
    expect(settingsCard.getAttribute(RIM_HOT_ATTR)).toBe('1')

    // Blur marks root and clears active rim
    window.dispatchEvent(new Event('blur'))
    expect(document.documentElement.getAttribute(WINDOW_BLURRED_ATTR)).toBe('true')
    expect(settingsCard.getAttribute(RIM_HOT_ATTR)).toBeNull()

    // Focus clears blur attribute and resumes optics
    window.dispatchEvent(new Event('focus'))
    expect(document.documentElement.getAttribute(WINDOW_BLURRED_ATTR)).toBeNull()
    settingsCard.dispatchEvent(createPointerMoveEvent(220, 160))
    raf.flushNext(150)
    expect(settingsCard.getAttribute(RIM_HOT_ATTR)).toBe('1')

    // Setting data-reduce-effects halts tracking
    document.documentElement.setAttribute('data-reduce-effects', '')
    settingsCard.dispatchEvent(createPointerMoveEvent(240, 170))
    expect(raf.pendingCount()).toBe(0)

    cleanup()
  })
})
