<?php

declare(strict_types=1);

namespace App\Http\Middleware;

use Illuminate\Http\Request;
use Inertia\Middleware;

class HandleInertiaRequests extends Middleware
{
    protected $rootView = 'app';

    /**
     * @return array<string, mixed>
     */
    public function share(Request $request): array
    {
        // A public link looks the same to everyone, signed in or not.
        $user = $request->routeIs('share.show') ? null : $request->user();

        return [
            ...parent::share($request),
            'auth' => ['user' => $user ? ['id' => $user->id, 'email' => $user->email] : null],
            'status' => fn () => $request->session()->get('status'),
        ];
    }
}
