<?php

declare(strict_types=1);

use App\Mail\SignInLink;
use App\Models\User;
use Illuminate\Support\Facades\Mail;
use Inertia\Testing\AssertableInertia;

beforeEach(function () {
    Mail::fake();
    config(['sift.marketing' => false, 'sift.signups' => 'token', 'sift.signup_token' => 'open-sesame-token']);
});

test('a self-hosted server sends the homepage to sign-in and is not indexed', function () {
    $response = $this->get('/');

    $response->assertRedirect('/login');
    $response->assertHeader('X-Robots-Tag', 'noindex');
    $this->get('/changelog')->assertNotFound();
});

test('a self-hosted server shows a plain not-found page', function () {
    $this->get('/no-such-page')->assertNotFound()->assertDontSee('This page left the call.');
});

test('the sign-in page says whether new accounts need a token', function () {
    $this->get('/login')->assertInertia(fn (AssertableInertia $page) => $page
        ->component('Entry')
        ->where('marketing', false)
        ->where('needsToken', true));

    config(['sift.marketing' => true, 'sift.signups' => 'open']);
    $this->get('/login')->assertInertia(fn (AssertableInertia $page) => $page
        ->where('marketing', true)
        ->where('needsToken', false));
});

test('a new address gets a link only with the access token', function () {
    $this->post('/login', ['email' => 'priya@example.com'])->assertRedirect('/login');
    Mail::assertNothingSent();

    $this->post('/login', ['email' => 'priya@example.com', 'access_token' => 'open-sesame-token'])
        ->assertRedirect('/login');
    Mail::assertSent(SignInLink::class, 1);
});

test('a wrong access token is an error whether or not the address has an account', function () {
    User::factory()->create(['email' => 'known@example.com']);

    $this->post('/login', ['email' => 'known@example.com', 'access_token' => 'wrong'])
        ->assertSessionHasErrors('access_token');
    $this->post('/login', ['email' => 'new@example.com', 'access_token' => 'wrong'])
        ->assertSessionHasErrors('access_token');
    Mail::assertNothingSent();
});

test('an existing account signs in without the token', function () {
    User::factory()->create(['email' => 'known@example.com']);

    $this->post('/login', ['email' => 'known@example.com']);

    Mail::assertSent(SignInLink::class, 1);
});

test('token sign-ups with no token configured let nobody new in', function () {
    config(['sift.signup_token' => null]);

    $this->post('/login', ['email' => 'priya@example.com', 'access_token' => ''])->assertRedirect('/login');
    $this->post('/login', ['email' => 'priya@example.com'])->assertRedirect('/login');

    Mail::assertNothingSent();
});

test('the defaults are a self-hosted server that needs a token', function () {
    $config = (string) file_get_contents(config_path('sift.php'));

    expect($config)->toContain("env('SIFT_MARKETING', false)")->toContain("env('SIFT_SIGNUPS', 'token')");
});
