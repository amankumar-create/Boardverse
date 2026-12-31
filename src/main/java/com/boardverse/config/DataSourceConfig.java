package com.boardverse.config;

import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnExpression;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import javax.sql.DataSource;
import java.net.URI;

/**
 * Production database via a single DATABASE_URL env var, the format every
 * free host hands you (Neon, Render, Railway, Supabase):
 *   postgres://user:password@host:5432/dbname?sslmode=require
 *
 * When DATABASE_URL is set it wins over the default H2 file DB, no profile
 * needed. SPRING_DATASOURCE_URL / _USERNAME / _PASSWORD also work via
 * Spring's relaxed binding if you prefer explicit JDBC settings.
 */
@Configuration
public class DataSourceConfig {

    @Bean
    @ConditionalOnExpression("'${DATABASE_URL:}' != ''")
    public DataSource dataSource(@Value("${DATABASE_URL}") String databaseUrl) {
        URI uri = URI.create(databaseUrl.trim());
        String userInfo = uri.getUserInfo() == null ? "" : uri.getUserInfo();
        String[] credentials = userInfo.split(":", 2);
        int port = uri.getPort() == -1 ? 5432 : uri.getPort();
        String jdbcUrl = "jdbc:postgresql://" + uri.getHost() + ":" + port + uri.getPath()
                + (uri.getQuery() != null ? "?" + uri.getQuery() : "");

        HikariConfig config = new HikariConfig();
        config.setJdbcUrl(jdbcUrl);
        config.setUsername(credentials.length > 0 ? credentials[0] : "");
        config.setPassword(credentials.length > 1 ? credentials[1] : "");
        config.setDriverClassName("org.postgresql.Driver");
        // Small pool: free Postgres tiers cap connections, free app tiers cap RAM.
        config.setMaximumPoolSize(5);
        config.setMinimumIdle(1);
        return new HikariDataSource(config);
    }
}
