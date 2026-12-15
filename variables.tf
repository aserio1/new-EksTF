aws sqs list-queues --region us-east-1 --output table

export AWS_PAGER=""

OUTPUT="$HOME/REPOS/sqs_nonprod_inventory.csv"

echo "QueueName,QueueARN,CreatedWith,ManagedBy,Environment,Ticket,POC,GitReference,Tags" > "$OUTPUT"

aws sqs list-queues --region us-east-1 --output json | jq -r '.QueueUrls[]?' | while IFS= read -r URL; do

    NAME="${URL##*/}"

    echo "Processing: $NAME"

    ARN=$(aws sqs get-queue-attributes --queue-url "$URL" --attribute-names QueueArn --region us-east-1 --query 'Attributes.QueueArn' --output text) || continue

    GIT_REF=$(git -C "$HOME/REPOS/cloudops" grep -l -F "$NAME" -- '*.tf' '*.tfvars' | paste -sd ';' -)

    aws sqs list-queue-tags --queue-url "$URL" --region us-east-1 --output json |
    jq -r --arg name "$NAME" --arg arn "$ARN" --arg git "$GIT_REF" '
        (.Tags // {}) as $t |
        [
            $name,
            $arn,
            ($t.CreatedWith // "Unknown"),
            ($t.ManagedBy // "Unknown"),
            ($t.Environment // $t.environment // $t.op_env // ""),
            ($t.Tickets // $t.Ticket // ""),
            ($t.POC // $t["ECS:Poc"] // ""),
            $git,
            ($t | tojson)
        ] | @csv
    ' >> "$OUTPUT"

done

echo "========================================"
echo "SQS INVENTORY SUMMARY"
echo "========================================"
echo "Environment    : Nonprod"
echo "Region         : us-east-1"
echo "Queues exported: $(($(wc -l < "$OUTPUT") - 1))"
echo "Report location: $OUTPUT"
echo "========================================"

