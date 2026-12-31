export type SharedProps = {
  auth: { user: { id: string; email: string } | null }
  status: string | null
}
