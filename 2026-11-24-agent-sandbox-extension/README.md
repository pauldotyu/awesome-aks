# Run isolated AI agent workloads with the Agent Sandbox and Pod snapshot cluster extensions for AKS

Source: https://learn.microsoft.com/en-us/azure/aks/pod-snapshot-cluster-extension?pivots=sandbox-kata

Capture and restore workload state using the Pod snapshot cluster extension

Extension is based on the open-source Agent Sandbox project. This walkthrough will guide you through setting up and running the extension with Kata.

Use cases in which you would want to use this extension include:

- Running AI coding agents in isolated and secure environments
- Interactive notebook sessions
- Project provides declarative API for managing individual stateful workloads
- You describe the execution environment's container image, runtime and resource requirements as `Sandbox` resources
- The extension's controller creates and manages the pod for that environment
- Use either Kata or Azure Container Instances for isolation

Important considerations:

- Each extension installation supports only one runtime at a time - cluster extensions don't support service-principal based clusters
- Ensure AKS cluster has managed identity enabled
- Supported Kubernetes version 1.35 or later
- Pod sandboxing enabled and Kata VM isolation v2 configured - not the earlier `kata-vm-isolation` feature. Check AKS release tracker to make sure AKS 1025 is supported in the region you are deploying to
- Not supported on AKS Automatic


