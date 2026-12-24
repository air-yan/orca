import { homedir } from 'node:os'
import { join } from 'node:path'
import { afterEach, expect, it, vi } from 'vitest'
import { app } from 'electron'
import { captureOrcaRootTraceAtEntry } from '../agent-hooks/installation/orca-root-trace'
import {
  configureDevUserDataPath,
  configureOrcaUserDataPathEnv,
  patchPackagedProcessPath,
  shouldDisableHttp2ForElectronNetworking
} from './configure-process'
import {
  getDevInstanceIdentity,
  shouldApplyPreReadyAppName
} from './profile-startup/dev-instance-identity'
import { readActiveProfileId } from './network-compatibility/http1-compatibility-profile-state'

vi.mock('electron', () => ({
  app: {
    isPackaged: true,
    getPath: vi.fn((name: string) => (name === 'appData' ? '/qa/app-data' : '/qa/user-data')),
    setPath: vi.fn(),
    getName: () => 'Orca'
  }
}))
vi.mock('../agent-hooks/installation/orca-root-trace', () => ({
  captureOrcaRootTraceAtEntry: vi.fn(),
  desktopOrcaEntryTraceInput: () => [[], []]
}))
vi.mock('./network-compatibility/http1-compatibility-profile-state', () => ({
  readActiveProfileId: vi.fn(),
  hasMissingProfileStateDatabaseWithRetainedAuthority: () => false,
  readPersistedHttp1CompatibilityMode: () => false
}))
vi.mock('./network-compatibility/http1-compatibility-marker', () => ({
  readHttp1CompatibilityMarker: () => null
}))

const originalPlatform = Object.getOwnPropertyDescriptor(process, 'platform')
const originalPath = process.env.PATH
const originalPathCapital = process.env.Path

const originalUserDataPath = process.env.ORCA_USER_DATA_PATH
const originalArgv = [...process.argv]

afterEach(() => {
  vi.mocked(readActiveProfileId).mockReset()
  vi.mocked(captureOrcaRootTraceAtEntry).mockReset()
  vi.mocked(app.setPath).mockReset()
  process.argv = [...originalArgv]
  if (originalUserDataPath === undefined) {
    delete process.env.ORCA_USER_DATA_PATH
  } else {
    process.env.ORCA_USER_DATA_PATH = originalUserDataPath
  }
  if (originalPlatform) {
    Object.defineProperty(process, 'platform', originalPlatform)
  }
  process.env.PATH = originalPath
  if (originalPathCapital === undefined) {
    delete process.env.Path
  } else {
    process.env.Path = originalPathCapital
  }
})

it('prepends Windows shims and appends npm, pnpm, and Yarn bins behind the inherited PATH', () => {
  const home = homedir()
  const system = 'C:\\Windows\\System32'
  Object.defineProperty(process, 'platform', { configurable: true, value: 'win32' })
  delete process.env.Path
  process.env.PATH = system

  patchPackagedProcessPath()

  const segments = (process.env.PATH ?? '').split(';')
  for (const shim of [join(home, '.volta', 'bin'), join(home, '.local', 'bin')]) {
    expect(segments.indexOf(shim)).toBeGreaterThan(-1)
    expect(segments.indexOf(shim)).toBeLessThan(segments.indexOf(system))
  }
  for (const fallback of [
    join(home, 'AppData', 'Roaming', 'npm'),
    join(home, 'AppData', 'Local', 'pnpm'),
    join(home, 'AppData', 'Local', 'Yarn', 'bin')
  ]) {
    expect(segments.indexOf(fallback)).toBeGreaterThan(segments.indexOf(system))
  }
})

it('a saved launch reads no profile index before the instance lock', () => {
  vi.mocked(readActiveProfileId).mockReturnValue('local-default')
  configureOrcaUserDataPathEnv()
  expect(readActiveProfileId).not.toHaveBeenCalled()
  expect(captureOrcaRootTraceAtEntry).toHaveBeenCalledTimes(1)
  shouldDisableHttp2ForElectronNetworking()
  expect(readActiveProfileId).toHaveBeenCalledTimes(1)
})

it('uses packaged Orca casing on macOS and lowercase orca elsewhere for --use-main-profile', () => {
  process.argv = [...originalArgv, '--use-main-profile']

  Object.defineProperty(process, 'platform', { configurable: true, value: 'darwin' })
  configureDevUserDataPath(true)
  expect(app.setPath).toHaveBeenLastCalledWith('userData', join('/qa/app-data', 'Orca'))

  Object.defineProperty(process, 'platform', { configurable: true, value: 'win32' })
  configureDevUserDataPath(true)
  expect(app.setPath).toHaveBeenLastCalledWith('userData', join('/qa/app-data', 'orca'))

  const identity = getDevInstanceIdentity(true)
  expect(identity.appName).toBe('Orca')
  expect(identity.isDev).toBe(false)
  expect(shouldApplyPreReadyAppName(identity)).toBe(true)
})
