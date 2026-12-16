"""What every service shares: authentication, coded errors and JSON."""

import hmac
import json

import grpc

from adapters.base.errors import AdapterError
from services.log import log

TOKEN_ENV = "MLSTUDIO_TOKEN"
TOKEN_HEADER = "x-mlstudio-token"
ERROR_HEADER = "x-mlstudio-error-code"
_ADAPTER_STATUS = {
    "ARTIFACT_NOT_FOUND": grpc.StatusCode.NOT_FOUND,
    "ARTIFACT_CORRUPT": grpc.StatusCode.INVALID_ARGUMENT,
    "UNSUPPORTED_FORMAT": grpc.StatusCode.INVALID_ARGUMENT,
    "DEPENDENCY_MISSING": grpc.StatusCode.FAILED_PRECONDITION,
    "RESOURCE_EXHAUSTED": grpc.StatusCode.RESOURCE_EXHAUSTED,
    "INVALID_REQUEST": grpc.StatusCode.INVALID_ARGUMENT,
    # FAILED_PRECONDITION, not UNAVAILABLE: clients retry UNAVAILABLE as if the worker were down.
    "DEVICE_UNAVAILABLE": grpc.StatusCode.FAILED_PRECONDITION,
    "UNSAFE_FORMAT_REQUIRES_CONSENT": grpc.StatusCode.FAILED_PRECONDITION,
    "INTERNAL_ERROR": grpc.StatusCode.INTERNAL,
}


class TokenInterceptor(grpc.ServerInterceptor):
    def __init__(self, token: str):
        self._token = token.encode()

    def intercept_service(self, continuation, details):
        sent = dict(details.invocation_metadata or ()).get(TOKEN_HEADER, "")
        if hmac.compare_digest(sent.encode(), self._token):
            return continuation(details)
        handler = continuation(details)
        if handler is None:
            return None

        def deny(request, context):
            context.abort(grpc.StatusCode.UNAUTHENTICATED, "invalid token")

        factory = (
            grpc.unary_stream_rpc_method_handler
            if handler.response_streaming
            else grpc.unary_unary_rpc_method_handler
        )
        return factory(
            deny,
            request_deserializer=handler.request_deserializer,
            response_serializer=handler.response_serializer,
        )


def abort(context, error):
    """Turns an adapter or unexpected failure into a coded gRPC error."""
    if isinstance(error, AdapterError):
        code, message = error.code, str(error)
    elif isinstance(error, ImportError):
        code, message = "DEPENDENCY_MISSING", "A package needed for this feature is missing."
    elif isinstance(error, MemoryError):
        code, message = "RESOURCE_EXHAUSTED", "Not enough memory."
    else:
        # Never echo the exception text: it can contain paths or data.
        code, message = "INTERNAL_ERROR", "The worker failed unexpectedly."
    log("warning" if code != "INTERNAL_ERROR" else "error", code, message)
    context.set_trailing_metadata(((ERROR_HEADER, code),))
    context.abort(_ADAPTER_STATUS[code], message)


def adapt(context, operation, *arguments):
    """Runs an adapter call and turns its errors into coded gRPC errors."""
    try:
        return operation(*arguments)
    except (AdapterError, ImportError, MemoryError) as error:
        abort(context, error)
    except Exception as error:
        log("error", "INTERNAL_ERROR", f"unexpected {type(error).__name__}")
        abort(context, error)


def dump(value) -> str:
    return json.dumps(value, separators=(",", ":"), allow_nan=False)
