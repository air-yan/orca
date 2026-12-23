import { useEffect } from 'react'
import {
  HORIZON_FRAME_INTERVAL_MS,
  HORIZON_MIN_DELTA_PCT,
  HORIZON_SHIFT_VAR,
  OVERLAY_PROXIMITY_PX,
  OVERLAY_SCAN_INTERVAL_MS,
  POINTER_OPTICS_TOKEN,
  RIM_HOT_ATTR,
  RIM_X_VAR,
  RIM_Y_VAR,
  SP_PROXIMITY_OVERLAY_SELECTOR,
  SP_RIM_SELECTOR,
  USER_CUSTOM_CSS_STYLE_ID,
  WINDOW_BLURRED_ATTR,
  clearRimSurface,
  computeHorizonShiftPct,
  distanceToRect,
  findNearestOverlayHit,
  isSecuritySurface,
  queryOpenPrismOverlays
} from './user-custom-css-optics-targets'

export {
  HORIZON_SHIFT_VAR,
  POINTER_OPTICS_TOKEN,
  RIM_HOT_ATTR,
  RIM_X_VAR,
  RIM_Y_VAR,
  SP_PROXIMITY_OVERLAY_SELECTOR,
  SP_RIM_SELECTOR,
  USER_CUSTOM_CSS_STYLE_ID,
  WINDOW_BLURRED_ATTR
}

const REDUCED_MOTION_QUERY = '(prefers-reduced-motion: reduce)'

export function isUserCustomCssPointerOpticsEnabled(): boolean {
  if (typeof document === 'undefined' || typeof window === 'undefined') {
    return false
  }
  if (!document.getElementById(USER_CUSTOM_CSS_STYLE_ID)) {
    return false
  }
  return (
    window
      .getComputedStyle(document.documentElement)
      .getPropertyValue(POINTER_OPTICS_TOKEN)
      .trim() === '1'
  )
}

/**
 * Installs a single passive pointermove + rAF optical rim & horizon parallax tracker
 * while a user custom stylesheet explicitly opts in via `--sp-pointer-optics: 1`.
 */
export function installUserCustomCssOptics(): () => void {
  if (typeof window === 'undefined' || typeof document === 'undefined') {
    return () => {}
  }

  const root = document.documentElement
  const reducedMotionMq =
    typeof window.matchMedia === 'function' ? window.matchMedia(REDUCED_MOTION_QUERY) : null

  let activeSurface: HTMLElement | null = null
  let activeSurfaceRect: DOMRect | null = null
  let activeSurfaceIsOverlay = false
  let lastLocalX: number | null = null
  let lastLocalY: number | null = null
  let rafId: number | null = null
  let pendingX = 0
  let pendingY = 0
  let pendingTarget: EventTarget | null = null
  let lastHorizonShiftPct: number | null = null
  let lastHorizonAt = -HORIZON_FRAME_INTERVAL_MS
  let cachedOverlays: HTMLElement[] = []
  let lastOverlayScanAt = -OVERLAY_SCAN_INTERVAL_MS
  let overlaysDirty = true

  const isMotionDisabled = (): boolean =>
    root.hasAttribute('data-reduce-effects') || reducedMotionMq?.matches === true

  const clearHorizonShift = (): void => {
    root.style.removeProperty(HORIZON_SHIFT_VAR)
    lastHorizonShiftPct = null
    lastHorizonAt = -HORIZON_FRAME_INTERVAL_MS
  }

  const clearActiveTracking = (): void => {
    activeSurfaceRect = null
    activeSurfaceIsOverlay = false
    lastLocalX = null
    lastLocalY = null
    clearRimSurface(activeSurface)
    activeSurface = null
  }

  const resetActive = (): void => {
    if (rafId !== null) {
      window.cancelAnimationFrame(rafId)
      rafId = null
    }
    pendingTarget = null
    clearActiveTracking()
  }

  const invalidateLayout = (): void => {
    activeSurfaceRect = null
    overlaysDirty = true
  }

  const markOverlaysDirty = (): void => {
    overlaysDirty = true
  }

  const getOpenOverlays = (now: number): HTMLElement[] => {
    if (
      cachedOverlays.some(
        (overlay) =>
          !overlay.isConnected ||
          overlay.getAttribute('data-state') === 'closed' ||
          isSecuritySurface(overlay)
      )
    ) {
      cachedOverlays = []
      overlaysDirty = true
    }
    if (
      overlaysDirty ||
      (cachedOverlays.length === 0 && now - lastOverlayScanAt >= OVERLAY_SCAN_INTERVAL_MS)
    ) {
      overlaysDirty = false
      lastOverlayScanAt = now
      cachedOverlays = queryOpenPrismOverlays()
    }
    return cachedOverlays
  }

  const findClosestProximityOverlay = (
    x: number,
    y: number,
    now: number
  ): { surface: HTMLElement; rect: DOMRect } | null => {
    if (
      activeSurface &&
      activeSurfaceIsOverlay &&
      activeSurfaceRect &&
      activeSurface.isConnected &&
      activeSurface.getAttribute('data-state') !== 'closed' &&
      !overlaysDirty &&
      cachedOverlays.length <= 1
    ) {
      return distanceToRect(x, y, activeSurfaceRect) <= OVERLAY_PROXIMITY_PX
        ? { surface: activeSurface, rect: activeSurfaceRect }
        : null
    }
    return findNearestOverlayHit(getOpenOverlays(now), x, y)
  }

  const flush = (now: number): void => {
    rafId = null
    if (
      isMotionDisabled() ||
      document.hidden ||
      root.getAttribute(WINDOW_BLURRED_ATTR) === 'true'
    ) {
      resetActive()
      clearHorizonShift()
      return
    }

    const viewportW = window.innerWidth
    if (viewportW > 0 && now - lastHorizonAt >= HORIZON_FRAME_INTERVAL_MS) {
      const clampedShift = computeHorizonShiftPct(pendingX, viewportW)
      if (
        lastHorizonShiftPct === null ||
        Math.abs(clampedShift - lastHorizonShiftPct) >= HORIZON_MIN_DELTA_PCT
      ) {
        root.style.setProperty(HORIZON_SHIFT_VAR, `${clampedShift}%`)
        lastHorizonShiftPct = clampedShift
      }
      lastHorizonAt = now
    }

    const targetEl = pendingTarget instanceof Element ? pendingTarget : null
    if (isSecuritySurface(targetEl)) {
      clearActiveTracking()
      return
    }

    let nextSurface: HTMLElement | null = null
    let nextRect: DOMRect | null = null
    let nextIsOverlay = false

    const directHit = targetEl?.closest<HTMLElement>(SP_RIM_SELECTOR) ?? null
    if (directHit && !isSecuritySurface(directHit)) {
      nextSurface = directHit
      nextIsOverlay = directHit.matches(SP_PROXIMITY_OVERLAY_SELECTOR)
      nextRect =
        activeSurface === directHit && activeSurfaceRect
          ? activeSurfaceRect
          : directHit.getBoundingClientRect()
    } else {
      const proximityHit = findClosestProximityOverlay(pendingX, pendingY, now)
      if (proximityHit) {
        nextSurface = proximityHit.surface
        nextRect = proximityHit.rect
        nextIsOverlay = true
      }
    }

    const surfaceChanged = activeSurface !== nextSurface
    if (surfaceChanged) {
      clearRimSurface(activeSurface)
      activeSurface = nextSurface
      activeSurfaceRect = nextRect
      activeSurfaceIsOverlay = nextIsOverlay
      lastLocalX = null
      lastLocalY = null
    } else if (nextRect) {
      activeSurfaceRect = nextRect
    }

    if (!nextSurface || !nextRect) {
      return
    }

    const localX = Math.round(pendingX - nextRect.left)
    const localY = Math.round(pendingY - nextRect.top)
    if (surfaceChanged || localX !== lastLocalX) {
      nextSurface.style.setProperty(RIM_X_VAR, `${localX}px`)
      lastLocalX = localX
    }
    if (surfaceChanged || localY !== lastLocalY) {
      nextSurface.style.setProperty(RIM_Y_VAR, `${localY}px`)
      lastLocalY = localY
    }
    if (nextSurface.getAttribute(RIM_HOT_ATTR) !== '1') {
      nextSurface.setAttribute(RIM_HOT_ATTR, '1')
    }
  }

  const handlePointerMove = (event: PointerEvent): void => {
    if (event.pointerType === 'touch' || isMotionDisabled()) {
      return
    }
    pendingX = event.clientX
    pendingY = event.clientY
    pendingTarget = event.target
    if (rafId === null) {
      rafId = window.requestAnimationFrame(flush)
    }
  }

  const setWindowBlurred = (blurred: boolean): void => {
    if (blurred) {
      root.setAttribute(WINDOW_BLURRED_ATTR, 'true')
      resetActive()
    } else {
      root.removeAttribute(WINDOW_BLURRED_ATTR)
    }
  }

  const handleWindowBlur = (): void => setWindowBlurred(true)
  const handleWindowFocus = (): void => {
    if (!document.hidden) {
      setWindowBlurred(false)
    }
  }
  const handleVisibilityChange = (): void => setWindowBlurred(document.hidden)
  const handleMotionPreferenceChange = (): void => {
    if (isMotionDisabled()) {
      resetActive()
      clearHorizonShift()
    }
  }

  if (document.hidden) {
    root.setAttribute(WINDOW_BLURRED_ATTR, 'true')
  }

  const reduceEffectsObserver =
    typeof MutationObserver !== 'undefined'
      ? new MutationObserver(handleMotionPreferenceChange)
      : null
  reduceEffectsObserver?.observe(root, {
    attributes: true,
    attributeFilter: ['data-reduce-effects']
  })

  reducedMotionMq?.addEventListener('change', handleMotionPreferenceChange)
  window.addEventListener('pointermove', handlePointerMove, { passive: true })
  window.addEventListener('pointerdown', markOverlaysDirty, { passive: true, capture: true })
  window.addEventListener('keydown', markOverlaysDirty, { passive: true, capture: true })
  window.addEventListener('resize', invalidateLayout, { passive: true })
  window.addEventListener('scroll', invalidateLayout, { passive: true, capture: true })
  document.addEventListener('pointerleave', resetActive, { passive: true })
  window.addEventListener('blur', handleWindowBlur)
  window.addEventListener('focus', handleWindowFocus)
  document.addEventListener('visibilitychange', handleVisibilityChange)

  return () => {
    resetActive()
    clearHorizonShift()
    root.removeAttribute(WINDOW_BLURRED_ATTR)
    cachedOverlays = []
    reduceEffectsObserver?.disconnect()
    reducedMotionMq?.removeEventListener('change', handleMotionPreferenceChange)
    window.removeEventListener('pointermove', handlePointerMove)
    window.removeEventListener('pointerdown', markOverlaysDirty, { capture: true })
    window.removeEventListener('keydown', markOverlaysDirty, { capture: true })
    window.removeEventListener('resize', invalidateLayout)
    window.removeEventListener('scroll', invalidateLayout, { capture: true })
    document.removeEventListener('pointerleave', resetActive)
    window.removeEventListener('blur', handleWindowBlur)
    window.removeEventListener('focus', handleWindowFocus)
    document.removeEventListener('visibilitychange', handleVisibilityChange)
  }
}

/** Activates opt-in pointer optics only when ~/.orca/custom.css declares `--sp-pointer-optics: 1`. */
export function useUserCustomCssOptics(customCssRevision: number): void {
  useEffect(() => {
    if (!isUserCustomCssPointerOpticsEnabled()) {
      return
    }
    return installUserCustomCssOptics()
  }, [customCssRevision])
}
