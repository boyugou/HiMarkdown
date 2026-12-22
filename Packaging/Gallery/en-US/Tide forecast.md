# Tide forecast

The height of the water is a sum of slow waves, one for each pull of the Moon and the Sun:

$$
h(t) = h_0 + \sum_{i=1}^{n} A_i \cos(\omega_i t + \varphi_i)
$$

## From the gauge to the plan

```mermaid
flowchart LR
  A[Tide gauge] --> B[Fit the waves]
  B --> C{Below 0.3 m?}
  C -->|Yes| D[Plan a visit]
  C -->|No| E[Next day]
```

## In code

```python
def height(t, mean, waves):
    return mean + sum(a * cos(w * t + p) for a, w, p in waves)
```
