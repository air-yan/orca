export type CustomCssSnapshot = {
  css: string | null
  path: string
}

export type CustomCssApi = {
  read: () => Promise<CustomCssSnapshot>
  onChanged: (callback: (snapshot: CustomCssSnapshot) => void) => () => void
}
