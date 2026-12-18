# Use an official PHP image with Apache
FROM php:8.4-apache AS base

# Install system dependencies and PHP extensions required by Moodle
RUN apt-get update && apt-get install -y \
    libicu-dev \
    libpq-dev \
    libmariadb-dev \
    libzip-dev \
    libgd-dev \
    libjpeg62-turbo-dev \
    libfreetype-dev \
    libwebp-dev \
    libxml2-dev \
    libonig-dev \
    sudo \
    git \
    unzip \
    vim \
    nano \
    locales \
    && rm -rf /var/lib/apt/lists/*

# Install Composer from the official image
COPY --from=composer:2 /usr/bin/composer /usr/local/bin/composer

# Build GD with JPEG, FreeType and WebP support
RUN docker-php-ext-configure gd --with-jpeg --with-freetype --with-webp

RUN docker-php-ext-install -j$(nproc) \
    intl \
    pdo_mysql \
    mysqli \
    zip \
    gd \
    xml \
    opcache \
    soap \
    exif

# PHP Redis extension, used for sessions and caches
RUN pecl install -D 'enable-redis-igbinary="no" enable-redis-lzf="no" enable-redis-zstd="no" enable-redis-msgpack="no" enable-redis-lz4="no" enable-redis-lz4-bundled="no"' redis-6.3.0 \
    && docker-php-ext-enable redis \
    && rm -rf /tmp/pear

# Configure PHP settings
RUN echo 'zend.exception_ignore_args = On' >> /usr/local/etc/php/php.ini
RUN echo 'max_input_vars = 5000' >> /usr/local/etc/php/php.ini

# Configure Apache
RUN a2enmod rewrite
RUN echo "ServerName localhost" >> /etc/apache2/apache2.conf

# Set DocumentRoot for Moodle 5.0+
RUN sed -i 's|DocumentRoot /var/www/html|DocumentRoot /var/www/html/moodle/public|' /etc/apache2/sites-available/000-default.conf
COPY moodle-apache.conf /tmp/moodle-apache.conf
RUN cat /tmp/moodle-apache.conf >> /etc/apache2/sites-available/000-default.conf

# Set working directory
WORKDIR /var/www/html

# Download Moodle when the image is built.
# MOODLE_VERSION is the branch, for example stable501. MOODLE_URL overrides the
# download link, for example to pin a release. Change MOODLE_BUILD to any new
# value to force a fresh download, because Docker caches this step.
ARG MOODLE_VERSION=stable501
ARG MOODLE_URL=
ARG MOODLE_BUILD=
RUN set -eu; \
    url="${MOODLE_URL:-https://packaging.moodle.org/${MOODLE_VERSION}/moodle-latest-${MOODLE_VERSION#stable}.zip}"; \
    echo "Moodle download: $url (build: ${MOODLE_BUILD:-none})"; \
    curl -fsSL -o moodle.zip "$url"; \
    unzip -q moodle.zip; \
    rm moodle.zip; \
    composer install --no-dev --classmap-authoritative --working-dir=moodle; \
    chown -R www-data:www-data moodle

# Copy custom Moodle configuration in container
COPY --chown=www-data:www-data config-dist.php moodle/config.php

FROM base AS runtime

# Copy entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Expose port 80
EXPOSE 80

# Set entrypoint and command
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["apache2-foreground"]
