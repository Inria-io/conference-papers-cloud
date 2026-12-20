"""Manage only the project S3 bucket without requesting Object Lock APIs."""
import argparse
import json
import os
import subprocess
import sys


def run(*args, check=True):
    result = subprocess.run(
        ["aws", "--no-cli-pager", "--output", "json", *args],
        text=True,
        capture_output=True,
        check=False,
    )
    if check and result.returncode:
        raise SystemExit(result.stderr.strip())
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["ensure", "delete"])
    parser.add_argument("bucket")
    parser.add_argument("region")
    parser.add_argument("account")
    parser.add_argument("prefix")
    if len(sys.argv) == 1:
        arguments = [
            os.environ[f"PROJECT_BUCKET_{field}"]
            for field in ("ACTION", "NAME", "REGION", "ACCOUNT", "PREFIX")
        ]
        args = parser.parse_args(arguments)
    else:
        args = parser.parse_args()
    if args.bucket != f"{args.prefix}-{args.account}" or not args.prefix.startswith("ci-"):
        raise SystemExit("Unexpected bucket name")
    identity = run("sts", "get-caller-identity", "--region", args.region)
    if json.loads(identity.stdout)["Account"] != args.account:
        raise SystemExit("AWS credentials belong to the wrong account")

    def s3(operation, *parameters, check=True):
        return run(
            "s3api",
            operation,
            "--bucket", args.bucket,
            "--region", args.region,
            "--expected-bucket-owner", args.account,
            *parameters,
            check=check,
        )

    head = s3("head-bucket", check=False)
    missing = head.returncode != 0 and (
        "(404)" in head.stderr or "Not Found" in head.stderr or "NoSuchBucket" in head.stderr
    )
    if head.returncode and not missing:
        raise SystemExit(head.stderr.strip())
    if args.action == "ensure":
        if missing:
            command = ["s3api", "create-bucket", "--bucket", args.bucket, "--region", args.region]
            if args.region != "us-east-1":
                command.extend(["--create-bucket-configuration", f"LocationConstraint={args.region}"])
            run(*command)
        # Preserve project identification for teardown. No access policy is relaxed.
        s3("put-bucket-tagging", "--tagging", json.dumps({
            "TagSet": [{"Key": "Project", "Value": args.prefix},
                       {"Key": "Course", "Value": "CSS4005"}]
        }))
        print(f"Project bucket ready: {args.bucket}")
        return
    if missing:
        return
    tags = json.loads(s3("get-bucket-tagging").stdout)["TagSet"]
    if not any(t["Key"] == "Project" and t["Value"] == args.prefix for t in tags):
        raise SystemExit("Project tag missing; refusing to delete bucket")
    while True:
        versions = json.loads(s3("list-object-versions", "--no-paginate").stdout)
        entries = versions.get("Versions", []) + versions.get("DeleteMarkers", [])
        objects = [{"Key": v["Key"], "VersionId": v["VersionId"]} for v in entries]
        if not objects:
            break
        for offset in range(0, len(objects), 1000):
            payload = json.dumps({"Objects": objects[offset:offset + 1000], "Quiet": True})
            result = json.loads(s3("delete-objects", "--delete", payload).stdout)
            if result.get("Errors"):
                raise SystemExit("S3 object deletion failed: " + str(result["Errors"]))
    while True:
        contents = json.loads(s3("list-objects-v2", "--no-paginate").stdout).get("Contents", [])
        if not contents:
            break
        payload = json.dumps({"Objects": [{"Key": v["Key"]} for v in contents], "Quiet": True})
        result = json.loads(s3("delete-objects", "--delete", payload).stdout)
        if result.get("Errors"):
            raise SystemExit("S3 object deletion failed: " + str(result["Errors"]))
    s3("delete-bucket")
    print(f"Project bucket deleted: {args.bucket}")


if __name__ == "__main__":
    main()
