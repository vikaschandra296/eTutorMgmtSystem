package com.etutor.shared.configuration;

import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.security.SecurityScheme;
import org.springdoc.core.models.GroupedOpenApi;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;

@Configuration(proxyBeanMethods = false)
@Profile("local-docs")
public class OpenApiConfiguration {
    @Bean
    OpenAPI etutorApi() {
        return new OpenAPI()
            .info(new Info().title("eTutor Management System API").version("v1"))
            .schemaRequirement("bearerAuth", new SecurityScheme()
                .type(SecurityScheme.Type.HTTP).scheme("bearer").bearerFormat("JWT"));
    }

    @Bean GroupedOpenApi institutionApi() { return group("institution"); }
    @Bean GroupedOpenApi academicApi() { return group("academic"); }
    @Bean GroupedOpenApi admissionApi() { return group("admission"); }
    @Bean GroupedOpenApi financeApi() { return group("finance"); }
    @Bean GroupedOpenApi platformApi() { return group("platform"); }

    private GroupedOpenApi group(String name) {
        return GroupedOpenApi.builder().group(name).pathsToMatch("/v1/" + name + "/**").build();
    }
}
