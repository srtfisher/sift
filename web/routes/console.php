<?php

declare(strict_types=1);

use App\Models\User;
use Illuminate\Support\Facades\Artisan;

Artisan::command('sift:token {email} {--name=Development}', function (string $email) {
    if (app()->environment('production')) {
        $this->error('Device tokens are issued through the approval page in production.');

        return 1;
    }

    $user = User::firstOrCreate(['email' => strtolower($email)]);
    $name = $this->option('name');
    $this->line($user->createToken(is_string($name) ? $name : 'Development')->plainTextToken);

    return 0;
})->purpose('Create a device token for local development and tests');
