<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('key_wraps', function (Blueprint $table) {
            $table->id();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->string('kind', 32);
            $table->unsignedInteger('generation');
            $table->json('wrap');
            $table->timestamps();
            $table->unique(['user_id', 'kind']);
        });

        Schema::create('meetings', function (Blueprint $table) {
            $table->id();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->uuid('sync_id');
            $table->unsignedInteger('version')->default(1);
            $table->timestamp('deleted_at')->nullable();
            $table->timestamps();
            $table->unique(['user_id', 'sync_id']);
        });

        Schema::create('parts', function (Blueprint $table) {
            $table->id();
            $table->foreignId('meeting_id')->constrained()->cascadeOnDelete();
            $table->string('name', 16);
            $table->unsignedInteger('version')->default(1);
            $table->unsignedInteger('generation');
            $table->longText('sealed');
            $table->unsignedInteger('size');
            $table->timestamps();
            $table->unique(['meeting_id', 'name']);
        });

        Schema::create('device_requests', function (Blueprint $table) {
            $table->id();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->string('device_name');
            $table->string('challenge', 43);
            $table->string('code_hash', 64)->unique();
            $table->timestamp('expires_at');
            $table->timestamp('used_at')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('device_requests');
        Schema::dropIfExists('parts');
        Schema::dropIfExists('meetings');
        Schema::dropIfExists('key_wraps');
    }
};
