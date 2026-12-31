<?php

declare(strict_types=1);

namespace App\Http\Controllers;

use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use Inertia\Inertia;
use Inertia\Response;

/**
 * The browser half of signing a Mac in: the person approves the device here,
 * and is sent back to Sift with a one-time code.
 */
class DeviceApprovalController extends Controller
{
    public function create(Request $request): Response
    {
        $request = $this->validated($request);

        return Inertia::render('ApproveDevice', $request);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $this->validated($request);
        /** @var User $user */
        $user = $request->user();

        $code = Str::random(48);
        $user->deviceRequests()->create([
            'device_name' => $data['name'],
            'challenge' => $data['challenge'],
            'code_hash' => hash('sha256', $code),
            'expires_at' => now()->addMinutes((int) config('sift.device_code_minutes')),
        ]);

        return redirect()->route('devices.approved')->with('device_url', 'sift://sync/connected?code='.$code);
    }

    public function approved(Request $request): Response|RedirectResponse
    {
        $url = $request->session()->get('device_url');
        if (! is_string($url)) {
            return redirect()->route('notes');
        }

        return Inertia::render('DeviceApproved', ['url' => $url]);
    }

    /**
     * @return array{name: string, challenge: string}
     */
    private function validated(Request $request): array
    {
        $validator = validator($request->only('name', 'challenge'), [
            'name' => ['required', 'string', 'max:100'],
            'challenge' => ['required', 'string', 'regex:/^[A-Za-z0-9_-]{43}$/'],
        ]);
        abort_if($validator->fails(), 400, 'This link from Sift is incomplete. Start again from Settings.');

        /** @var array{name: string, challenge: string} */
        return $validator->validated();
    }
}
