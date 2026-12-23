export const USER_CUSTOM_CSS_STYLE_ID = 'orca-user-custom-css'
export const POINTER_OPTICS_TOKEN = '--sp-pointer-optics'
export const WINDOW_BLURRED_ATTR = 'data-window-blurred'
export const RIM_HOT_ATTR = 'data-sp-rim-hot'
export const RIM_X_VAR = '--sp-rim-x'
export const RIM_Y_VAR = '--sp-rim-y'
export const HORIZON_SHIFT_VAR = '--sp-horizon-shift'

export const HORIZON_FRAME_INTERVAL_MS = 33
export const HORIZON_MAX_SHIFT_PCT = 6
export const HORIZON_MIN_DELTA_PCT = 0.15
export const OVERLAY_PROXIMITY_PX = 96
export const OVERLAY_SCAN_INTERVAL_MS = 150

const SECURITY_CHROME_SELECTOR = '.plugin-security-chrome'

export const SP_PROXIMITY_OVERLAY_SELECTOR = [
  '[data-slot="dialog-content"]',
  '[data-slot="command-dialog-content"]',
  '[data-slot="popover-content"]',
  '[data-slot="dropdown-menu-content"]',
  '[data-slot="dropdown-menu-sub-content"]',
  '[data-slot="context-menu-content"]',
  '[data-slot="context-menu-sub-content"]',
  '[data-slot="select-content"]',
  '[data-slot="hover-card-content"]'
].join(', ')

export const SP_RIM_SELECTOR = [
  '[data-sp-prism-rim="true"]',
  '.native-chat-composer-card',
  '[data-native-chat-approval-card="true"]',
  '[data-native-chat-question-card]',
  '[data-bot-home-banner]',
  SP_PROXIMITY_OVERLAY_SELECTOR,
  '[data-tab-group-strip-id] .bg-pill-active-bg',
  '[data-settings-group-card]',
  '[data-settings-card] .rounded-xl.border',
  '[data-settings-card] .bg-card',
  '[data-slot="card"]'
].join(', ')

export function isSecuritySurface(element: Element | null): boolean {
  return element !== null && element.closest(SECURITY_CHROME_SELECTOR) !== null
}

export function clearRimSurface(element: HTMLElement | null): void {
  if (!element) {
    return
  }
  element.removeAttribute(RIM_HOT_ATTR)
  element.style.removeProperty(RIM_X_VAR)
  element.style.removeProperty(RIM_Y_VAR)
}

export function distanceToRect(x: number, y: number, rect: DOMRect): number {
  const dx = Math.max(rect.left - x, 0, x - rect.right)
  const dy = Math.max(rect.top - y, 0, y - rect.bottom)
  return Math.hypot(dx, dy)
}

export function computeHorizonShiftPct(clientX: number, viewportWidth: number): number {
  const normalized = Math.max(0, Math.min(1, clientX / viewportWidth))
  const rawShift = Math.round((normalized - 0.5) * 2 * HORIZON_MAX_SHIFT_PCT * 100) / 100
  return Math.max(-HORIZON_MAX_SHIFT_PCT, Math.min(HORIZON_MAX_SHIFT_PCT, rawShift))
}

export function queryOpenPrismOverlays(): HTMLElement[] {
  return Array.from(document.querySelectorAll<HTMLElement>(SP_PROXIMITY_OVERLAY_SELECTOR)).filter(
    (overlay) => overlay.getAttribute('data-state') !== 'closed' && !isSecuritySurface(overlay)
  )
}

export function findNearestOverlayHit(
  overlays: readonly HTMLElement[],
  x: number,
  y: number
): { surface: HTMLElement; rect: DOMRect } | null {
  let closestSurface: HTMLElement | null = null
  let closestRect: DOMRect | null = null
  let closestDist = OVERLAY_PROXIMITY_PX

  for (const overlay of overlays) {
    const rect = overlay.getBoundingClientRect()
    if (rect.width === 0 && rect.height === 0) {
      continue
    }
    const dist = distanceToRect(x, y, rect)
    if (dist <= closestDist) {
      closestDist = dist
      closestSurface = overlay
      closestRect = rect
    }
  }

  return closestSurface && closestRect ? { surface: closestSurface, rect: closestRect } : null
}
