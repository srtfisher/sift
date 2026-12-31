<?php

declare(strict_types=1);

use App\Http\Controllers\Auth\LoginLinkController;
use App\Http\Controllers\Auth\SessionController;
use Illuminate\Support\Facades\Route;
use Inertia\Inertia;

Route::get('/', fn () => Inertia::render('Entry'))->name('home');

Route::post('/login', [LoginLinkController::class, 'store'])->middleware('throttle:login-links')->name('login.send');
Route::get('/login/{token}', [LoginLinkController::class, 'show'])->name('login.confirm');
Route::post('/login/{token}', [LoginLinkController::class, 'consume'])->middleware('throttle:60,1')->name('login.consume');
Route::post('/logout', [SessionController::class, 'destroy'])->name('logout');
