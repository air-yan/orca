import { ipcRenderer } from 'electron'
import { subscribeToIpc } from '../subscribe-to-ipc'
import type { CustomCssApi, CustomCssSnapshot } from './custom-css-api'

export const customCssApi: CustomCssApi = {
  read: () => ipcRenderer.invoke('customCss:read'),
  onChanged: (callback) => {
    const listener = (_event: Electron.IpcRendererEvent, snapshot: CustomCssSnapshot) =>
      callback(snapshot)
    return subscribeToIpc('customCss:changed', listener)
  }
}
