package com.boardverse.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.http.CacheControl;
import org.springframework.web.servlet.config.annotation.ResourceHandlerRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

/**
 * Flutter web entry files must never be cached by browsers or service
 * workers, otherwise deploys keep serving the old app (new games show
 * "No renderer registered"). Hashed assets keep default caching.
 */
@Configuration
public class WebCacheConfig implements WebMvcConfigurer {

    @Override
    public void addResourceHandlers(ResourceHandlerRegistry registry) {
        registry.addResourceHandler(
                        "/index.html",
                        "/main.dart.js",
                        "/flutter_bootstrap.js",
                        "/flutter.js",
                        "/flutter_service_worker.js",
                        "/manifest.json",
                        "/version.json")
                .addResourceLocations("classpath:/static/")
                .setCacheControl(CacheControl.noStore());
    }
}
