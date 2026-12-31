<?php

declare(strict_types=1);

use App\Http\Controllers\Api\AccountController;
use App\Http\Controllers\Api\AiAppController;
use App\Http\Controllers\Api\DeviceController;
use App\Http\Controllers\Api\ItemController;
use App\Http\Controllers\Api\KeyController;
use App\Http\Controllers\Api\ShareController;
use Illuminate\Support\Facades\Route;

Route::post('/devices/token', [DeviceController::class, 'token'])->middleware('throttle:20,1');

Route::get('/public/shares/{share}', [ShareController::class, 'show'])->where('share', '[A-Za-z0-9_-]{22}')->middleware('throttle:60,1');

Route::middleware('auth:sanctum')->group(function () {
    Route::get('/account', [AccountController::class, 'show']);
    Route::delete('/account', [AccountController::class, 'destroy']);
    Route::get('/passkeys', [AccountController::class, 'passkeys']);

    Route::get('/key', [KeyController::class, 'show']);
    Route::put('/key', [KeyController::class, 'update']);

    Route::get('/items', [ItemController::class, 'index']);
    Route::get('/metas', [ItemController::class, 'metas']);
    Route::get('/items/{meeting}/{part}', [ItemController::class, 'show'])->whereUuid('meeting');
    Route::put('/items/{meeting}/{part}', [ItemController::class, 'update'])->whereUuid('meeting');
    Route::delete('/items/{meeting}', [ItemController::class, 'destroy'])->whereUuid('meeting');

    Route::get('/shares', [ShareController::class, 'index']);
    Route::put('/shares/{share}', [ShareController::class, 'update'])->where('share', '[A-Za-z0-9_-]{22}');
    Route::delete('/shares/{share}', [ShareController::class, 'destroy'])->where('share', '[A-Za-z0-9_-]{22}');

    Route::get('/ai-apps', [AiAppController::class, 'index']);
    Route::put('/ai-apps/{client}', [AiAppController::class, 'update'])->whereUuid('client');
    Route::delete('/ai-apps/{client}', [AiAppController::class, 'destroy'])->whereUuid('client');

    Route::get('/devices', [DeviceController::class, 'index']);
    Route::delete('/devices/{device}', [DeviceController::class, 'destroy'])->whereNumber('device');
});
