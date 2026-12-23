# Shore Survey 2026

The survey follows the same twelve stations as last year. Each one is counted at low water, by two people, on three days, and the numbers go into the log before anybody moves on.

## 调查方法

本次调查共记录到十七个物种，其中帽贝的数量比去年增加了约一成。四号和九号站点在三月关闭，因此统计从四月开始。

1. Place the frame at the marker.
2. Count every animal inside the frame, and write the number in the log before moving on to the next one, even when nobody is waiting.
   - Limpets smaller than 5 mm count as juveniles.
   - Mussels are measured, not counted.

     ```swift
     let juveniles = limpets.filter { $0.size < 5 }
     ```
3. Photograph the frame.

- [x] Data entered
- [ ] Photographs named
  - [ ] Station 4

> The tide decides when we work, and nobody argues with it.
>
> - A list in a quote
> - with two items

> [!NOTE]
> Stations 4 and 9 were closed in March.

### Results

| Station | Species | March | April |
| --- | --- | ---: | ---: |
| 1 | Common limpet | 112 | 118 |
| 2 | Beadlet anemone | 14 | 17 |
| 3 | Dog whelk, found below the weed | 45 | 39 |

```swift
struct Count: Codable {
    let station: Int
    let species: String
}
```

A last paragraph with `inline code`, a [link](https://example.com), and **bold** words.

---

#### Notes

The next survey is in September.
