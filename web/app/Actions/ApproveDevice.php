<?php

declare(strict_types=1);

namespace App\Actions;

use App\Models\User;
use Illuminate\Support\Str;

class ApproveDevice
{
    /**
     * Records that the account approved a Mac, and returns the one-time code the Mac exchanges for its token.
     */
    public function handle(User $user, string $deviceName, string $challenge): string
    {
        $code = Str::random(48);
        $user->deviceRequests()->create([
            'device_name' => $deviceName,
            'challenge' => $challenge,
            'code_hash' => hash('sha256', $code),
            'expires_at' => now()->addMinutes((int) config('sift.device_code_minutes')),
        ]);

        return $code;
    }
}
