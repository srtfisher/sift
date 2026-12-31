<?php

declare(strict_types=1);

use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(RefreshDatabase::class)
    ->beforeEach(fn () => config(['sift.marketing' => true, 'sift.signups' => 'open', 'sift.signup_token' => null]))
    ->in('Feature');
