<?php

declare(strict_types=1);

use App\Mail\SignInLink;
use App\Models\LoginLink;
use App\Models\User;
use Illuminate\Support\Facades\Mail;
use Inertia\Testing\AssertableInertia;

beforeEach(function () {
    Mail::fake();
});

/** Requests a link and returns the token from the mail that was sent. */
function requestLink(string $email): string
{
    test()->post('/login', ['email' => $email])->assertRedirect('/login');

    $token = null;
    Mail::assertSent(SignInLink::class, function (SignInLink $mail) use (&$token, $email) {
        $token = $mail->token;

        return $mail->hasTo($email);
    });

    return (string) $token;
}

test('requesting a link sends one mail and stores only a hash', function () {
    $token = requestLink('priya@example.com');

    Mail::assertSentCount(1);
    $link = LoginLink::sole();
    expect($link->email)->toBe('priya@example.com')
        ->and($link->token_hash)->toBe(hash('sha256', $token))
        ->and($link->token_hash)->not->toContain($token);
    $this->assertDatabaseCount('users', 0);
});

test('the address is trimmed and lowercased', function () {
    $this->post('/login', ['email' => '  Priya@Example.com '])->assertRedirect('/login');

    expect(LoginLink::sole()->email)->toBe('priya@example.com');
});

test('the response is the same for known and unknown emails', function () {
    config(['sift.signups' => 'closed']);
    User::factory()->create(['email' => 'known@example.com']);

    $known = $this->post('/login', ['email' => 'known@example.com']);
    $unknown = $this->post('/login', ['email' => 'unknown@example.com']);

    expect($unknown->status())->toBe($known->status())
        ->and($unknown->headers->get('Location'))->toBe($known->headers->get('Location'))
        ->and(session('status'))->toBe('link-sent');
});

test('a GET of the sign-in link does not consume it', function () {
    $token = requestLink('priya@example.com');

    $this->get("/login/{$token}")
        ->assertOk()
        ->assertInertia(fn (AssertableInertia $page) => $page->component('ConfirmSignIn')->where('valid', true));
    $this->get("/login/{$token}")->assertOk();

    $this->assertGuest();
    expect(LoginLink::sole()->used_at)->toBeNull();
});

test('posting the link signs in and creates the account', function () {
    $token = requestLink('priya@example.com');

    $this->post("/login/{$token}")->assertRedirect('/notes');

    $this->assertAuthenticatedAs(User::where('email', 'priya@example.com')->sole());
});

test('posting the link signs in to an existing account', function () {
    $user = User::factory()->create(['email' => 'priya@example.com']);
    $token = requestLink('priya@example.com');

    $this->post("/login/{$token}");

    $this->assertAuthenticatedAs($user);
    $this->assertDatabaseCount('users', 1);
});

test('a link works once', function () {
    $token = requestLink('priya@example.com');
    $this->post("/login/{$token}");
    $this->post('/logout')->assertRedirect('/');

    $this->post("/login/{$token}")->assertRedirect("/login/{$token}");

    $this->assertGuest();
    $this->get("/login/{$token}")
        ->assertInertia(fn (AssertableInertia $page) => $page->where('valid', false));
});

test('a link expires after 15 minutes', function () {
    $token = requestLink('priya@example.com');

    $this->travel(14)->minutes();
    $this->get("/login/{$token}")->assertInertia(fn (AssertableInertia $page) => $page->where('valid', true));

    $this->travel(2)->minutes();
    $this->post("/login/{$token}");
    $this->assertGuest();
});

test('an unknown token is shown as invalid', function () {
    $this->get('/login/'.str_repeat('a', 64))
        ->assertOk()
        ->assertInertia(fn (AssertableInertia $page) => $page->where('valid', false));
});

test('closed sign-ups send nothing to an unknown email but do to an allowlisted one', function () {
    config(['sift.signups' => 'closed', 'sift.allowlist' => ['marcus@example.com']]);
    User::factory()->create(['email' => 'known@example.com']);

    $this->post('/login', ['email' => 'stranger@example.com']);
    Mail::assertNothingSent();

    $this->post('/login', ['email' => 'Marcus@example.com']);
    $this->post('/login', ['email' => 'known@example.com']);
    Mail::assertSentCount(2);
});

test('link requests are rate limited by address', function () {
    foreach (range(1, 5) as $i) {
        $this->post('/login', ['email' => 'priya@example.com'])->assertRedirect('/login');
    }
    Mail::assertSentCount(5);

    $this->post('/login', ['email' => 'priya@example.com'])->assertRedirect('/login');
    Mail::assertSentCount(5);
});

test('link requests are rate limited by network', function () {
    foreach (range(1, 20) as $i) {
        $this->post('/login', ['email' => "person{$i}@example.com"]);
    }

    $this->post('/login', ['email' => 'one-more@example.com'])->assertStatus(429);
    Mail::assertSentCount(20);
});

test('an invalid address is rejected', function () {
    $this->post('/login', ['email' => 'not-an-email'])->assertSessionHasErrors('email');
    Mail::assertNothingSent();
});

test('the link returns to the page that asked for sign-in', function () {
    $this->withSession(['url.intended' => url('/devices/connect?name=Mac')])
        ->post('/login', ['email' => 'priya@example.com']);
    $token = null;
    Mail::assertSent(SignInLink::class, function (SignInLink $mail) use (&$token) {
        $token = $mail->token;

        return true;
    });

    $this->post("/login/{$token}")->assertRedirect('/devices/connect?name=Mac');
});

test('an intended address on another site is ignored', function () {
    $this->withSession(['url.intended' => 'https://evil.example/steal'])
        ->post('/login', ['email' => 'priya@example.com']);

    expect(LoginLink::sole()->intended)->toBeNull();
});

test('signed-in pages share the account with the page', function () {
    $user = User::factory()->create();

    $this->actingAs($user)->get('/notes')
        ->assertInertia(fn (AssertableInertia $page) => $page->where('auth.user.email', $user->email));
});

test('the mail carries the link in both its HTML and plain text', function () {
    $mail = new SignInLink('the-token');
    $url = route('login.confirm', ['token' => 'the-token']);

    $mail->assertSeeInHtml('href="'.$url.'"', false);
    $mail->assertSeeInText($url);
});
