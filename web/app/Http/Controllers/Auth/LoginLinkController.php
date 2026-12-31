<?php

declare(strict_types=1);

namespace App\Http\Controllers\Auth;

use App\Actions\ConsumeLoginLink;
use App\Actions\SendLoginLink;
use App\Http\Controllers\Controller;
use App\Models\LoginLink;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Inertia\Inertia;
use Inertia\Response;

class LoginLinkController extends Controller
{
    public function store(Request $request, SendLoginLink $send): RedirectResponse
    {
        $request->merge(['email' => strtolower(trim((string) $request->input('email')))]);
        $validated = $request->validate(['email' => ['required', 'email', 'max:254']]);

        $send->handle($validated['email'], $this->intendedPath($request));

        return redirect()->route('login')->with('status', 'link-sent');
    }

    /**
     * Shows a button instead of signing in, so mail scanners that open links don't use them up.
     */
    public function show(string $token): Response
    {
        return Inertia::render('ConfirmSignIn', [
            'token' => $token,
            'valid' => LoginLink::findUsable($token) !== null,
        ]);
    }

    public function consume(Request $request, string $token, ConsumeLoginLink $consume): RedirectResponse
    {
        $result = $consume->handle($token);
        if ($result === null) {
            return redirect()->route('login.confirm', ['token' => $token]);
        }

        [$user, $intended] = $result;
        Auth::login($user);
        $request->session()->regenerate();

        return redirect()->to($intended ?? route('notes', absolute: false));
    }

    /**
     * The page that sent the visitor to sign in, as a path on this site only.
     */
    private function intendedPath(Request $request): ?string
    {
        $intended = $request->session()->get('url.intended');
        if (! is_string($intended)) {
            return null;
        }

        $parts = parse_url($intended);
        if ($parts === false || ($parts['host'] ?? $request->getHost()) !== $request->getHost()) {
            return null;
        }

        $path = $parts['path'] ?? '/';
        if (! str_starts_with($path, '/') || str_starts_with($path, '//')) {
            return null;
        }

        return isset($parts['query']) ? $path.'?'.$parts['query'] : $path;
    }
}
