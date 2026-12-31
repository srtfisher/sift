<?php

declare(strict_types=1);

use App\Models\LoginLink;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Mail;

test('deleting the account removes every row that belongs to it and logs out', function () {
    Mail::fake();
    $user = User::factory()->create(['email' => 'priya@example.com']);
    $other = User::factory()->create(['email' => 'marcus@example.com']);
    $user->createToken('Priya’s Mac');
    $other->createToken('Marcus’s Mac');
    $this->post('/login', ['email' => 'priya@example.com']);
    $this->post('/login', ['email' => 'marcus@example.com']);
    DB::table('sessions')->insert([
        ['id' => 'a', 'user_id' => $user->id, 'payload' => '', 'last_activity' => 1],
        ['id' => 'b', 'user_id' => $other->id, 'payload' => '', 'last_activity' => 1],
    ]);

    $this->actingAs($user)->deleteJson('/api/v1/account')->assertNoContent();

    expect(User::pluck('email')->all())->toBe(['marcus@example.com'])
        ->and(LoginLink::pluck('email')->all())->toBe(['marcus@example.com'])
        ->and(DB::table('personal_access_tokens')->pluck('tokenable_id')->all())->toBe([$other->id])
        ->and(DB::table('sessions')->pluck('id')->all())->toBe(['b']);
    $this->assertGuest('web');
});

test('deleting an account needs sign-in', function () {
    $this->deleteJson('/api/v1/account')->assertUnauthorized();
});

test('a device token can delete its account', function () {
    $user = User::factory()->create();
    $token = $user->createToken('Mac')->plainTextToken;

    $this->withToken($token)->deleteJson('/api/v1/account')->assertNoContent();

    $this->assertDatabaseCount('users', 0);
    $this->assertDatabaseCount('personal_access_tokens', 0);
});
