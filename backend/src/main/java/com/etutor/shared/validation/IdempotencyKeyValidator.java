package com.etutor.shared.validation;
import jakarta.validation.ConstraintValidator;
import jakarta.validation.ConstraintValidatorContext;
public class IdempotencyKeyValidator implements ConstraintValidator<ValidIdempotencyKey, String> {
    @Override public boolean isValid(String value, ConstraintValidatorContext context) {
        return value != null && !value.isBlank() && value.equals(value.strip())
            && value.codePointCount(0, value.length()) <= 128;
    }
}
