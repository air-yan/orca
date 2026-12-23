import { mkdtemp, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { afterEach, describe, expect, it } from 'vitest'
import { readUserCustomCss, USER_CUSTOM_CSS_MAX_BYTES } from './user-custom-css'

const tempDirs: string[] = []

afterEach(async () => {
  await Promise.all(tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })))
})

describe('readUserCustomCss', () => {
  it('returns null when custom.css does not exist', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'orca-custom-css-'))
    tempDirs.push(dir)
    const missing = join(dir, 'custom.css')
    await expect(readUserCustomCss(missing)).resolves.toEqual({ css: null, path: missing })
  })

  it('reads a valid custom.css file', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'orca-custom-css-'))
    tempDirs.push(dir)
    const file = join(dir, 'custom.css')
    await writeFile(file, ':root { --radius: 0.75rem; }\n', 'utf8')
    await expect(readUserCustomCss(file)).resolves.toEqual({
      css: ':root { --radius: 0.75rem; }\n',
      path: file
    })
  })

  it('returns null for whitespace-only or oversized files', async () => {
    const dir = await mkdtemp(join(tmpdir(), 'orca-custom-css-'))
    tempDirs.push(dir)
    const emptyFile = join(dir, 'empty.css')
    await writeFile(emptyFile, '   \n\t  ', 'utf8')
    await expect(readUserCustomCss(emptyFile)).resolves.toEqual({ css: null, path: emptyFile })

    const hugeFile = join(dir, 'huge.css')
    await writeFile(hugeFile, 'a'.repeat(USER_CUSTOM_CSS_MAX_BYTES + 1), 'utf8')
    await expect(readUserCustomCss(hugeFile)).resolves.toEqual({ css: null, path: hugeFile })
  })
})
