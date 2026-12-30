module uim.studio.presentation.http.errors;

import uim.studio.domain.exceptions.errors;
import uim.web.http.status : HttpStatus;

/// HTTP status for an expected failure.
int statusOf(StudioException error) {
    if (cast(ValidationException) error) return HttpStatus.BadRequest;
    if (cast(UnauthorizedException) error) return HttpStatus.Unauthorized;
    if (cast(ForbiddenException) error) return HttpStatus.Forbidden;
    if (cast(NotFoundException) error) return HttpStatus.NotFound;
    if (cast(ConflictException) error) return HttpStatus.Conflict;
    if (cast(UnavailableException) error) return HttpStatus.ServiceUnavailable;
    return HttpStatus.InternalServerError;
}
