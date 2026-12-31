<?php

declare(strict_types=1);

namespace App\Mail;

use Illuminate\Mail\Mailable;
use Illuminate\Mail\Mailables\Content;
use Illuminate\Mail\Mailables\Envelope;

class SignInLink extends Mailable
{
    public function __construct(public readonly string $token) {}

    public function envelope(): Envelope
    {
        return new Envelope(subject: 'Your Sift sign-in link');
    }

    public function content(): Content
    {
        return new Content(view: 'mail.sign-in-link', text: 'mail.sign-in-link-text', with: [
            'url' => route('login.confirm', ['token' => $this->token]),
            'minutes' => config('sift.login_link_minutes'),
        ]);
    }
}
