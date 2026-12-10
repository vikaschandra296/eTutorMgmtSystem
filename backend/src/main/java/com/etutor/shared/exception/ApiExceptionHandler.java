package com.etutor.shared.exception;

import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingRequestHeaderException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.HandlerMethodValidationException;

@RestControllerAdvice
public class ApiExceptionHandler {
    @ExceptionHandler({MethodArgumentNotValidException.class,
        MissingRequestHeaderException.class, HttpMessageNotReadableException.class})
    public ProblemDetail invalidRequest(Exception exception) {
        return problem(HttpStatus.BAD_REQUEST, "Request validation failed.");
    }

    @ExceptionHandler(HandlerMethodValidationException.class)
    public ProblemDetail invalidMethod(HandlerMethodValidationException exception) {
        if (exception.isForReturnValue()) {
            return problem(HttpStatus.INTERNAL_SERVER_ERROR, "An internal error occurred.");
        }
        return problem(HttpStatus.BAD_REQUEST, "Request validation failed.");
    }

    private static ProblemDetail problem(HttpStatus status, String detail) {
        return ProblemDetail.forStatusAndDetail(status, detail);
    }
}
