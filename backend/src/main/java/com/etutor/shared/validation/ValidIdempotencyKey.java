package com.etutor.shared.validation;
import jakarta.validation.Constraint;
import jakarta.validation.Payload;
import java.lang.annotation.*;
@Documented
@Constraint(validatedBy = IdempotencyKeyValidator.class)
@Target({ElementType.PARAMETER, ElementType.FIELD, ElementType.RECORD_COMPONENT})
@Retention(RetentionPolicy.RUNTIME)
public @interface ValidIdempotencyKey {
    String message() default "Invalid idempotency key";
    Class<?>[] groups() default {};
    Class<? extends Payload>[] payload() default {};
}
