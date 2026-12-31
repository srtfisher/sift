import { createInertiaApp, type ResolvedComponent } from '@inertiajs/react'
import { createRoot } from 'react-dom/client'

const pages = import.meta.glob<ResolvedComponent>('./pages/**/*.tsx')

createInertiaApp({
  title: title => (title ? `${title} · Sift` : 'Sift'),
  // The progress bar styles itself with an injected <style>, which the content security policy forbids.
  progress: false,
  resolve: name => pages[`./pages/${name}.tsx`](),
  setup({ el, App, props }) {
    createRoot(el).render(<App {...props} />)
  },
})
