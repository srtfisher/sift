<?php

declare(strict_types=1);

use App\Http\Controllers\Auth\LoginLinkController;
use App\Http\Controllers\Auth\SessionController;
use App\Http\Controllers\DeviceApprovalController;
use App\Http\Controllers\LibraryController;
use App\Http\Controllers\PublicNoteController;
use App\Http\Controllers\SiteController;
use Illuminate\Support\Facades\Route;

Route::get('/', [SiteController::class, 'home'])->name('home');
Route::get('/changelog', [SiteController::class, 'changelog'])->name('site.changelog');

Route::middleware('guest')->group(function () {
    Route::get('/login', [LoginLinkController::class, 'create'])->name('login');
    Route::post('/login', [LoginLinkController::class, 'store'])->middleware('throttle:login-links')->name('login.send');
});
Route::get('/login/{token}', [LoginLinkController::class, 'show'])->name('login.confirm');
Route::post('/login/{token}', [LoginLinkController::class, 'consume'])->middleware('throttle:60,1')->name('login.consume');
Route::post('/logout', [SessionController::class, 'destroy'])->name('logout');

Route::get('/s/{share}', [PublicNoteController::class, 'show'])->where('share', '[A-Za-z0-9_-]{22}')->name('share.show');
Route::get('/s/{share}.md', [PublicNoteController::class, 'markdown'])->where('share', '[A-Za-z0-9_-]{22}')->name('share.markdown');

Route::middleware('auth')->group(function () {
    Route::get('/notes', [LibraryController::class, 'show'])->name('notes');
    Route::get('/welcome', [LibraryController::class, 'welcome'])->name('welcome');
    Route::post('/welcome', [LibraryController::class, 'finishWelcome']);

    Route::get('/devices/connect', [DeviceApprovalController::class, 'create'])->name('devices.connect');
    Route::post('/devices/connect', [DeviceApprovalController::class, 'store']);
    Route::get('/devices/approved', [DeviceApprovalController::class, 'approved'])->name('devices.approved');
});
