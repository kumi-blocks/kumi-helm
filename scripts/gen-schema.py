#!/usr/bin/env python3
"""Writes values.schema.json for every chart built on kumi-common, from the one definition below.

Usage: scripts/gen-schema.py [--check]. With --check it fails if a schema on disk differs.
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CHARTS = [
    "charts/core-kura",
    "charts/platform-hashira",
    "charts/platform-kagi",
    "charts/edge-torii",
    "charts/platform-nagare",
]

STR = {"type": "string"}
BOOL = {"type": "boolean"}
OBJ = {"type": "object"}
STR_MAP = {"type": "object", "additionalProperties": {"type": "string"}}
STR_LIST = {"type": "array", "items": STR}
INT0 = {"type": "integer", "minimum": 0}

IMAGE = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "registry": STR,
        "repository": STR,
        "tag": STR,
        "digest": STR,
        "pullPolicy": {"enum": ["Always", "IfNotPresent", "Never"]},
    },
}

PORT = {
    "type": "object",
    "required": ["name", "port"],
    "additionalProperties": False,
    "properties": {
        "name": STR,
        "port": {"type": "integer", "minimum": 1, "maximum": 65535},
        "targetPort": {"type": ["string", "integer"]},
        "nodePort": {"type": "integer"},
        "protocol": {"enum": ["TCP", "UDP", "SCTP"]},
        "appProtocol": STR,
    },
}

PROBE = {"type": ["object", "null"]}

COMPONENT = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "enabled": BOOL,
        "fullnameOverride": STR,
        "runMode": {"enum": ["api", "worker", "all"]},
        "replicas": INT0,
        "image": IMAGE,
        "command": STR_LIST,
        "args": STR_LIST,
        "ports": {
            "type": "array",
            "items": {
                "type": "object",
                "required": ["name", "containerPort"],
                "properties": {"name": STR, "containerPort": {"type": "integer"}, "protocol": STR},
            },
        },
        "config": STR_MAP,
        "secretEnv": STR_MAP,
        "existingSecret": STR,
        "inheritConfig": BOOL,
        "files": STR_MAP,
        "filesMountPath": STR,
        "env": {"type": "array", "items": OBJ},
        "probes": {
            "type": "object",
            "additionalProperties": False,
            "properties": {"startup": PROBE, "liveness": PROBE, "readiness": PROBE},
        },
        "resources": OBJ,
        "service": {
            "type": "object",
            "additionalProperties": False,
            "properties": {
                "enabled": BOOL,
                "type": {"enum": ["ClusterIP", "NodePort", "LoadBalancer"]},
                "annotations": STR_MAP,
                "ports": {"type": "array", "items": PORT},
            },
        },
        "expose": {
            "type": "object",
            "additionalProperties": False,
            "properties": {
                "enabled": BOOL,
                "type": {"enum": ["NodePort", "LoadBalancer"]},
                "annotations": STR_MAP,
                "externalTrafficPolicy": {"enum": ["Cluster", "Local"]},
                "loadBalancerSourceRanges": STR_LIST,
                "ports": {"type": "array", "items": PORT},
            },
        },
        "autoscaling": {
            "type": "object",
            "additionalProperties": False,
            "properties": {
                "enabled": BOOL,
                "minReplicas": {"type": "integer", "minimum": 1},
                "maxReplicas": {"type": "integer", "minimum": 1},
                "targetCPUUtilizationPercentage": {"type": "integer", "minimum": 1, "maximum": 100},
                "targetMemoryUtilizationPercentage": {"type": "integer", "minimum": 1, "maximum": 100},
            },
        },
        "pdb": {
            "type": "object",
            "additionalProperties": False,
            "properties": {
                "enabled": BOOL,
                "minAvailable": {"type": ["integer", "string"]},
                "maxUnavailable": {"type": ["integer", "string"]},
            },
        },
        "networkPolicy": {
            "type": "object",
            "additionalProperties": False,
            "properties": {"from": {"type": "array", "items": OBJ}, "allowAll": BOOL},
        },
        "nodeSelector": STR_MAP,
        "affinity": OBJ,
        "tolerations": {"type": "array", "items": OBJ},
        "topologySpreadConstraints": {"type": "array", "items": OBJ},
        "priorityClassName": STR,
        "podAnnotations": STR_MAP,
        "podLabels": STR_MAP,
        "podSecurityContext": OBJ,
        "securityContext": OBJ,
        "strategy": OBJ,
        "terminationGracePeriodSeconds": INT0,
        "tmpSizeLimit": STR,
        "extraVolumes": {"type": "array", "items": OBJ},
        "extraVolumeMounts": {"type": "array", "items": OBJ},
    },
}

JOB_COMMON = {
    "enabled": BOOL,
    "image": IMAGE,
    "resources": OBJ,
    "nodeSelector": STR_MAP,
    "tolerations": {"type": "array", "items": OBJ},
}

SCHEMA = {
    "$schema": "https://json-schema.org/draft-07/schema#",
    "type": "object",
    "additionalProperties": False,
    "required": ["image", "components"],
    "definitions": {"component": COMPONENT},
    "properties": {
        "kumi-common": OBJ,
        "nameOverride": STR,
        "global": {
            "type": "object",
            "properties": {
                "imageRegistry": STR,
                "imagePullSecrets": STR_LIST,
                "environment": STR,
                "otel": {"type": "object", "properties": {"endpoint": STR}},
            },
        },
        "image": dict(IMAGE, required=["repository"]),
        "imagePullSecrets": STR_LIST,
        "serviceAccount": {
            "type": "object",
            "additionalProperties": False,
            "properties": {"create": BOOL, "name": STR, "annotations": STR_MAP},
        },
        "config": STR_MAP,
        "secretEnv": STR_MAP,
        "existingSecret": STR,
        "files": STR_MAP,
        "networkPolicy": {
            "type": "object",
            "additionalProperties": False,
            "properties": {"enabled": BOOL, "from": {"type": "array", "items": OBJ}, "probeCIDRs": STR_LIST},
        },
        "componentDefaults": {"$ref": "#/definitions/component"},
        "components": {"type": "object", "additionalProperties": {"$ref": "#/definitions/component"}},
        "migrations": {
            "type": "object",
            "additionalProperties": False,
            "properties": dict(
                JOB_COMMON,
                command=STR_LIST,
                args=STR_LIST,
                config=STR_MAP,
                secretEnv=STR_MAP,
                existingSecret=STR,
                inheritConfig=BOOL,
                backoffLimit=INT0,
                activeDeadlineSeconds={"type": "integer", "minimum": 1},
                podSecurityContext=OBJ,
                securityContext=OBJ,
            ),
        },
        "topics": {
            "type": "object",
            "additionalProperties": False,
            "properties": dict(
                JOB_COMMON,
                brokers=STR,
                partitions={"type": "integer", "minimum": 1},
                replicas={"type": "integer", "minimum": 1},
                configs={"type": "object", "additionalProperties": {"type": ["string", "number"]}},
                names=STR_LIST,
            ),
        },
    },
}


# Keys only some charts have, added to the shared schema for those charts.
EXTRA_PROPERTIES = {
    "charts/platform-nagare": {
        "egress": {
            "type": "object",
            "additionalProperties": False,
            "properties": {
                "enabled": BOOL,
                "components": STR_LIST,
                "dns": OBJ,
                "internet": {"type": "object", "additionalProperties": False, "properties": {"enabled": BOOL}},
                "deniedCIDRs": STR_LIST,
                "to": {"type": "array", "items": OBJ},
            },
        },
    },
}


def build_schema(chart: str) -> dict:
    extra = EXTRA_PROPERTIES.get(chart)
    if not extra:
        return SCHEMA
    return dict(SCHEMA, properties=dict(SCHEMA["properties"], **extra))


def main() -> int:
    check = "--check" in sys.argv
    stale = []
    for chart in CHARTS:
        text = json.dumps(build_schema(chart), indent=2) + "\n"
        path = ROOT / chart / "values.schema.json"
        if check:
            if not path.exists() or path.read_text() != text:
                stale.append(str(path.relative_to(ROOT)))
        else:
            path.write_text(text)
    if stale:
        print("stale schemas, run scripts/gen-schema.py:", *stale, sep="\n  ")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
