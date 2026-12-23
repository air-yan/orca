import { app, BrowserWindow, ipcMain } from 'electron'
import {
  readUserCustomCss,
  watchUserCustomCss,
  type UserCustomCssSnapshot
} from '../window/desktop-integration/user-custom-css'

let stopWatcher: (() => void) | null = null

export function registerUserCustomCssHandlers(): void {
  ipcMain.removeHandler('customCss:read')
  ipcMain.handle('customCss:read', (): Promise<UserCustomCssSnapshot> => readUserCustomCss())

  stopWatcher?.()
  stopWatcher = watchUserCustomCss((snapshot) => {
    for (const window of BrowserWindow.getAllWindows()) {
      if (!window.isDestroyed()) {
        try {
          window.webContents.send('customCss:changed', snapshot)
        } catch {
          // Ignore windows that begin closing mid-broadcast.
        }
      }
    }
  })

  app.once('before-quit', () => {
    stopWatcher?.()
    stopWatcher = null
  })
}
