<?php

declare(strict_types=1);

namespace App\Http\Controllers;

use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Inertia\Inertia;
use Inertia\Response;

class LibraryController extends Controller
{
    /**
     * The library page. It carries no notes: the browser fetches them sealed and opens them itself.
     */
    public function show(Request $request): Response|RedirectResponse
    {
        /** @var User $user */
        $user = $request->user();
        if ($user->onboarded_at === null && $user->passphraseWrap() === null) {
            return redirect()->route('welcome');
        }

        return Inertia::render('Library', ['marketing' => (bool) config('sift.marketing')]);
    }

    public function welcome(): Response
    {
        return Inertia::render('Onboarding');
    }

    public function finishWelcome(Request $request): RedirectResponse
    {
        /** @var User $user */
        $user = $request->user();
        $user->forceFill(['onboarded_at' => now()])->save();

        return redirect()->route('notes');
    }
}
