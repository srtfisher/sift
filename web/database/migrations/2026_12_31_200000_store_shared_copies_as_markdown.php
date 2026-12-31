<?php

declare(strict_types=1);

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Links made before this held copies the server cannot open, so they are dropped.
     */
    public function up(): void
    {
        Schema::drop('shares');
        Schema::create('shares', function (Blueprint $table) {
            $table->string('id', 22)->primary();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('meeting_id')->constrained()->cascadeOnDelete();
            $table->text('title');
            $table->bigInteger('started_at')->nullable();
            $table->unsignedInteger('duration_minutes')->nullable();
            $table->longText('markdown');
            $table->boolean('action_items');
            $table->unsignedInteger('size');
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::drop('shares');
        Schema::create('shares', function (Blueprint $table) {
            $table->string('id', 22)->primary();
            $table->foreignUuid('user_id')->constrained()->cascadeOnDelete();
            $table->foreignId('meeting_id')->constrained()->cascadeOnDelete();
            $table->longText('sealed');
            $table->text('owner_sealed');
            $table->timestamps();
            $table->unsignedInteger('size')->default(0);
        });
    }
};
