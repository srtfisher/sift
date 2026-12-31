<!doctype html>
<html lang="en">
    <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <link rel="icon" href="/images/icon.svg">
        @isset($markdownUrl)
            <link rel="alternate" type="text/markdown" href="{{ $markdownUrl }}">
        @endisset
        @viteReactRefresh
        @vite(['resources/css/app.css', 'resources/js/app.tsx'])
        <x-inertia::head>
            <title>{{ $title ?? 'Sift' }}</title>
        </x-inertia::head>
    </head>
    <body>
        @isset($document)
            <noscript><pre>{{ $document }}</pre></noscript>
        @endisset
        <x-inertia::app />
    </body>
</html>
