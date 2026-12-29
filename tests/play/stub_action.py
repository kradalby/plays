"""Stands in for every Windows module: checks arguments, records the call."""

import json
import os
from pathlib import Path
from typing import Any

import yaml
from ansible.module_utils.common.arg_spec import ArgumentSpecValidator
from ansible.plugins.action import ActionBase

FIELDS = ("type", "elements", "required", "choices", "default", "aliases", "no_log")


def spec(options: dict[str, Any]) -> dict[str, Any]:
    """Turn module documentation into an argument spec."""
    result: dict[str, Any] = {}
    for name, doc in options.items():
        result[name] = {k: doc[k] for k in FIELDS if k in doc}
        if "choices" in doc:
            result[name]["choices"] = list(doc["choices"])
        if "suboptions" in doc:
            result[name]["options"] = spec(doc["suboptions"])
    return result


def documentation(action: str) -> dict[str, Any]:
    namespace, collection, module = action.split(".")
    path = f"{namespace}/{collection}/plugins/modules/{module}.py"
    scope: dict[str, Any] = {}
    # Ansible's import hooks break runpy here. The file is the pinned module itself.
    exec(Path(os.environ["STUB_REAL"], path).read_text(), scope)  # noqa: S102
    return yaml.safe_load(scope["DOCUMENTATION"])


class ActionModule(ActionBase):
    def run(
        self, tmp: str | None = None, task_vars: dict[str, Any] | None = None
    ) -> dict[str, Any]:
        result = super().run(tmp, task_vars)
        task, args = self._task, dict(self._task.args)
        checked = ArgumentSpecValidator(spec(documentation(task.action)["options"]))
        errors = checked.validate(args).error_messages
        if errors:
            return {**result, "failed": True, "msg": f"STUB {task.name}: {errors}"}
        module = task.action.rsplit(".", 1)[1]
        with open(os.environ["STUB_LOG"], "a") as log:
            log.write(json.dumps([module, task.name, args], default=str) + "\n")
        results = json.loads(os.environ["STUB_RESULTS"])
        # Real modules mask these secrets themselves. Everything else is up to no_log.
        args.pop("sensitive_parameters", None)
        result["invocation"] = {"module_args": args}
        return {**result, "changed": False, **results.get(module, {}), **results.get(task.name, {})}
