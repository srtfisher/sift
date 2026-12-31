<?php

declare(strict_types=1);

use App\Http\Controllers\Api\AccountController;
use App\Http\Controllers\Api\DeviceController;
use App\Http\Controllers\Api\ItemController;
use App\Http\Controllers\Api\KeyController;
use Illuminate\Support\Facades\Route;

Route::post('/devices/token', [DeviceController::class, 'token'])->middleware('throttle:20,1');

Route::middleware('auth:sanctum')->group(function () {
    Route::get('/account', [AccountController::class, 'show']);
    Route::delete('/account', [AccountController::class, 'destroy']);

    Route::get('/key', [KeyController::class, 'show']);
    Route::put('/key', [KeyController::class, 'update']);

    Route::get('/items', [ItemController::class, 'index']);
    Route::get('/metas', [ItemController::class, 'metas']);
    Route::get('/items/{meeting}/{part}', [ItemController::class, 'show'])->whereUuid('meeting');
    Route::put('/items/{meeting}/{part}', [ItemController::class, 'update'])->whereUuid('meeting');
    Route::delete('/items/{meeting}', [ItemController::class, 'destroy'])->whereUuid('meeting');

    Route::get('/devices', [DeviceController::class, 'index']);
    Route::delete('/devices/{device}', [DeviceController::class, 'destroy'])->whereNumber('device');
});
