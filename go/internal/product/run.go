package product

import (
	"bufio"
	"bytes"
	"context"
	"io"
	"os/exec"
	"strings"
)

func runScript(ctx context.Context, dir, script string, args []string, emit func(string)) (string, error) {
	var command *exec.Cmd
	if strings.HasSuffix(strings.ToLower(script), ".bat") || strings.HasSuffix(strings.ToLower(script), ".cmd") {
		line := script
		for _, arg := range args {
			line += " " + arg
		}
		command = exec.CommandContext(ctx, "cmd", "/c", line)
	} else {
		command = exec.CommandContext(ctx, "sh", append([]string{script}, args...)...)
	}
	command.Dir = dir
	reader, writer := io.Pipe()
	command.Stdout = writer
	command.Stderr = writer
	if err := command.Start(); err != nil {
		return "", err
	}
	done := make(chan struct{})
	var output bytes.Buffer
	go func() {
		defer close(done)
		scanner := bufio.NewScanner(reader)
		scanner.Buffer(make([]byte, 64*1024), 64*1024)
		var size int
		for scanner.Scan() {
			line := scanner.Text()
			size += len(line) + 1
			if size > 64*1024 {
				continue
			}
			output.WriteString(line)
			output.WriteByte('\n')
			if emit != nil && strings.TrimSpace(line) != "" {
				emit(line)
			}
		}
	}()
	err := command.Wait()
	_ = writer.Close()
	<-done
	_ = reader.Close()
	return output.String(), err
}
